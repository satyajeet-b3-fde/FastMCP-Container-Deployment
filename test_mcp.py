import asyncio, sys
from fastmcp import Client
async def main(url):
    async with Client(url) as c:
        tools = await c.list_tools()
        print("Tools:", [t.name for t in tools])
        for name,args in [("add",{"a":12,"b":30}),("subtract",{"a":100,"b":58}),("multiply",{"a":6,"b":7}),("divide",{"a":84,"b":2})]:
            r = await c.call_tool(name,args)
            print(f"{name}({args['a']}, {args['b']}) = {r.data}")
asyncio.run(main(sys.argv[1]))
