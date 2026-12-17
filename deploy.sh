#!/usr/bin/env bash
# Deploy the FastMCP Calculator Server to Azure Container Apps.
# Usage: ./deploy.sh <step>   (1..7) or ./deploy.sh all
set -euo pipefail
export MSYS_NO_PATHCONV=1

RG=rg-fastmcp-aca
LOCATION=swedencentral
ACR=acrfastmcp17122
IMAGE=fastmcp-calculator:v1
IDENTITY=id-fastmcp-acrpull
LAW=law-fastmcp
ENV=cae-fastmcp-ne
ENV_LOCATION=northeurope   # swedencentral env creation hung in "Waiting" for 50+ min on 2026-12-17
APP=ca-fastmcp-calculator

step1() { # Resource group
  az group create -n $RG -l $LOCATION -o table
}
step2() { # Container registry
  az acr create -g $RG -n $ACR --sku Basic -l $LOCATION --query "{name:name,loginServer:loginServer,sku:sku.name}" -o table
}
step3() { # Build the image in the cloud (no local Docker needed)
  az acr build -r $ACR -t $IMAGE --no-logs . -o none
  az acr repository show-tags -n $ACR --repository fastmcp-calculator -o table
}
step4() { # Managed identity that can pull from ACR
  az identity create -g $RG -n $IDENTITY -l $LOCATION --query "{name:name,principalId:principalId}" -o table
  local PID ACR_ID
  PID=$(az identity show -g $RG -n $IDENTITY --query principalId -o tsv)
  ACR_ID=$(az acr show -n $ACR --query id -o tsv)
  az role assignment create --assignee-object-id "$PID" --assignee-principal-type ServicePrincipal \
    --role AcrPull --scope "$ACR_ID" --query "{role:roleDefinitionName,scope:scope}" -o table
}
step5() { # Log Analytics + Container Apps environment
  az monitor log-analytics workspace create -g $RG -n $LAW -l $LOCATION --query "{name:name,state:provisioningState}" -o table
  local WID WKEY
  WID=$(az monitor log-analytics workspace show -g $RG -n $LAW --query customerId -o tsv)
  WKEY=$(az monitor log-analytics workspace get-shared-keys -g $RG -n $LAW --query primarySharedKey -o tsv)
  az containerapp env create -g $RG -n $ENV -l $ENV_LOCATION \
    --logs-workspace-id "$WID" --logs-workspace-key "$WKEY" \
    --query "{name:name,state:properties.provisioningState,domain:properties.defaultDomain}" -o table
}
step6() { # Container app with public HTTPS ingress on port 8000
  local ID_ID
  ID_ID=$(az identity show -g $RG -n $IDENTITY --query id -o tsv)
  az containerapp create -g $RG -n $APP --environment $ENV \
    --image $ACR.azurecr.io/$IMAGE \
    --registry-server $ACR.azurecr.io --registry-identity "$ID_ID" \
    --user-assigned "$ID_ID" \
    --ingress external --target-port 8000 \
    --cpu 0.5 --memory 1.0Gi --min-replicas 1 --max-replicas 1 \
    --query "{name:name,state:properties.provisioningState,fqdn:properties.configuration.ingress.fqdn}" -o table
}
step7() { # Verify
  local FQDN
  FQDN=$(az containerapp show -g $RG -n $APP --query properties.configuration.ingress.fqdn -o tsv)
  echo "MCP endpoint: https://$FQDN/mcp"
  echo "GET /health ->"; curl -s "https://$FQDN/health"; echo
}

case "${1:-all}" in
  all) for i in 1 2 3 4 5 6 7; do echo "== STEP $i =="; step$i; done ;;
  *) step"$1" ;;
esac
