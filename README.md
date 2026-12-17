# FastMCP Calculator on Azure Container Apps + Microsoft Foundry

A small [FastMCP](https://gofastmcp.com) server with four calculator tools (`add`, `subtract`, `multiply`, `divide`), deployed to **Azure Container Apps** and used as a **Model Context Protocol (MCP) tool** by a **Microsoft Foundry agent**.

The lab is used to teach three things:

1. How to package an MCP server in a container.
2. How to host it on Azure Container Apps and ship new versions.
3. How to connect it to a Foundry agent and test it in the playground.

## Architecture

```
 Students ──chat──▶ Foundry agent (calculator-agent, gpt-5.4-mini)
                          │  HTTPS POST /mcp  (MCP tool: calculator-mcp)
                          ▼
            Azure Container App (ca-fastmcp-calculator, FastMCP, port 8000)
                          ▲  pulls image (managed identity with AcrPull)
                          │
            Azure Container Registry (acrfastmcp17122)
                          ▲  docker push
                          │
            Developer laptop (VS Code terminal + Docker Desktop)
```

| Resource group | Resource | Type | Purpose |
|---|---|---|---|
| `rg-fastmcp-aca` | `acrfastmcp17122` | Container Registry (Basic) | Stores image tags v1, v2, ... |
| | `id-fastmcp-acrpull` | User-assigned managed identity | Has AcrPull; the app pulls images with it |
| | `law-fastmcp` | Log Analytics workspace | Container logs |
| | `cae-fastmcp-ne` | Container Apps environment (North Europe) | Hosting environment |
| | `ca-fastmcp-calculator` | Container App | The MCP server, public HTTPS `/mcp` |

The Foundry agent lives in your own Foundry project (any resource group). It is linked to the MCP server only by the `/mcp` URL.

## Project structure

| File | What it is |
|---|---|
| `server.py` | FastMCP server: 4 tools, `/mcp` (Streamable HTTP, stateless) and `/health` |
| `requirements.txt` | `fastmcp==4.2.10` |
| `Dockerfile`, `.dockerignore` | Container image (python:3.12-slim, port 8000) |
| `test_mcp.py` | MCP client test: lists the tools and calls each one |
| `deploy.sh` | First-time Azure setup in 7 steps (Git Bash) |

## Run locally

```powershell
python -m venv .venv
.venv\Scripts\pip install -r requirements.txt
.venv\Scripts\python server.py                         # serves http://127.0.0.1:8000/mcp
.venv\Scripts\python test_mcp.py http://localhost:8000/mcp
```

Expected output:

```
Tools: ['add', 'subtract', 'multiply', 'divide']
add(12, 30) = 42.0
...
```

The server reads `HOST` and `PORT` from the environment. The container sets `HOST=0.0.0.0` and `PORT=8000`.

## First-time deployment to Azure

You need the Azure CLI (`az login`) with the `containerapp` extension. Run each step in Git Bash:

```bash
./deploy.sh 1   # resource group
./deploy.sh 2   # container registry
./deploy.sh 3   # build the image in the cloud (az acr build, no local Docker needed)
./deploy.sh 4   # managed identity + AcrPull role
./deploy.sh 5   # Log Analytics + Container Apps environment
./deploy.sh 6   # Container App with external HTTPS ingress on port 8000
./deploy.sh 7   # print the MCP endpoint and call /health
```

Registry, resource and app names must be unique. Change the values at the top of `deploy.sh` before you run it in your own subscription.

## Ship a new version (VS Code terminal, 5 commands)

You don't need to recreate anything: only the image tag changes. Use a **new tag every time** (v4, v5, ...).

```powershell
az acr login --name acrfastmcp17122
docker build -t acrfastmcp17122.azurecr.io/fastmcp-calculator:v4 .
docker push acrfastmcp17122.azurecr.io/fastmcp-calculator:v4
az containerapp update -n ca-fastmcp-calculator -g rg-fastmcp-aca --image acrfastmcp17122.azurecr.io/fastmcp-calculator:v4 --query properties.provisioningState
curl.exe -s https://<your-app-fqdn>/health
```

`az containerapp update` creates a new revision and sends 100% of traffic to it. The `/mcp` URL does not change, so the Foundry agent needs no change.

## Connect to Microsoft Foundry

In [ai.azure.com](https://ai.azure.com) (New Foundry), open your project:

1. Go to **Agents > New agent > Build an agent** and pick your model (here `gpt-5.4-mini`).
2. Paste these instructions:
   > You are a calculator assistant. For every arithmetic request, call the Calculator MCP tools (add, subtract, multiply, divide) instead of computing in your head. For multi-step expressions, call the tools one step at a time and show each step. Report the final answer clearly.
3. Go to **Tools > Add > Add tools > Custom > Model Context Protocol (MCP) > Create** and fill in:
   - **Name:** `calculator-mcp` (letters, digits, periods and hyphens only)
   - **Remote MCP Server endpoint:** `https://<your-app-fqdn>/mcp` (must end with `/mcp`)
   - **Authentication:** `Unauthenticated`
4. Click **Connect**, then **Save**.

### Test prompts

| Prompt | Expected |
|---|---|
| What is (125 + 75) * 3 / 4 - 10? Use the calculator tools. | 4 tool calls, answer **140** |
| What is 1234 multiplied by 56? | **69104** |
| I bought 3 notebooks at 45.50 each and paid with 200. How much change do I get? | **63.5** |
| Divide 10 by 0. | Error *Cannot divide by zero* |
| Which tools do you have? | add, subtract, multiply, divide |

The playground asks you to approve each tool call.

## Cost

The app runs 0.5 vCPU and 1 GiB with 1 replica always on. At retail prices (December 2026):

- **10 hours** costs about ₹6.5 (about $0.07) for the registry. The Container Apps usage is normally covered by the monthly free allowance (180,000 vCPU-seconds and 360,000 GiB-seconds).
- **A full month always on** costs about ₹1,450 (about $16).

To pay nothing while idle, scale to zero between sessions. The first request after idle then has a cold start.

```powershell
az containerapp update -n ca-fastmcp-calculator -g rg-fastmcp-aca --min-replicas 0
```

## Clean up

```powershell
az group delete -n rg-fastmcp-aca --yes        # MCP server, registry, logs
```

The Foundry agent lives in the Foundry project. Delete it there: **Agents > calculator-agent > ... > Delete**.

## Security note

This demo endpoint is **public and unauthenticated**: anyone with the URL can call the tools. That is fine for a calculator, but not for tools that read or change data. For real use:

1. Add an API-key check in the server.
2. Store the key as a Container App secret.
3. Choose **Key-based** authentication in the Foundry MCP tool, or use Microsoft Entra.
