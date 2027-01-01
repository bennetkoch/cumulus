// Run only with a freshly built *demo* binary, never a private session.
import {strict as assert} from "node:assert";
import {Client as Legacy} from "@modelcontextprotocol/sdk/client/index.js";
import {StdioClientTransport as LegacyIO} from "@modelcontextprotocol/sdk/client/stdio.js";
import {Client} from "@modelcontextprotocol/client";
import {StdioClientTransport} from "@modelcontextprotocol/client/stdio";
import {resolve} from "node:path";

for(const [name,C,T] of [["legacy",Legacy,LegacyIO],["current",Client,StdioClientTransport]]){
    const client=new C({name:"kontur-check",version:"1.0.0"});
    const io=new T({command:resolve(process.argv[2]),args:[process.argv[3]==="--personal-test" ? "--personal" : process.argv[3]==="--menu-test" ? "--companion" : "--mcp"],stderr:"pipe"});
    try {
        await client.connect(io);
        const tools=await client.listTools();
        assert.equal(tools.tools.length, process.argv[3] === "--personal-test" ? 11 : 8);
        if (process.argv[3]==="--personal-test") {
            for(const item of tools.tools) {
                const answer=await client.callTool({name:item.name,arguments:{}});
                assert.equal(answer.isError,true);
                assert.equal(answer.structuredContent,undefined);
                assert.match(answer.content[0].text,/Access closed/);
            }
            console.log(name,"OK, all eleven personal MCP tools start locked");
            continue;
        }
        for(const item of tools.tools) {
            const result=await client.callTool({name:item.name,arguments:item.name==="simulate_habit" ? {category:"takeaway",monthly_cap:4,replacement_minor:600}:item.name==="optimize_routine" ? {maximum_swaps:10,options:[{category:"takeaway",max_swaps:6,replacement_minor:600},{category:"taxi",max_swaps:3,replacement_minor:300},{category:"dining",max_swaps:3,replacement_minor:800},{category:"coffee",max_swaps:4,replacement_minor:120}]}:{}});
            assert.equal(result.isError,false);
            assert.equal(result.structuredContent.source,"fictional_demo");
            if(item.name==="optimize_routine") {
                assert.equal(result.structuredContent.swaps,9);
                assert.deepEqual(result.structuredContent.test_net_minor,[18455,18976,19800]);
                assert.equal(result.structuredContent.training_floor_minor,15370);
            }
            if(item.name==="simulate_savings") {
                assert.equal(result.structuredContent.plan.months_at_goal,2);
                assert.equal(result.structuredContent.plan.simulated_average_minor,16516);
            }
        }
        const habit=await client.callTool({name:"simulate_habit",arguments:{category:"takeaway",monthly_cap:4,replacement_minor:600}});
        assert.equal(habit.structuredContent.monthly_effect_minor,10698);
        const locked=await client.callTool({name:"simulate_savings",arguments:{protect:["shopping"]}});
        assert(locked.structuredContent.plan.protect.includes("travel"));
        assert(!locked.structuredContent.plan.steps.some(x=>x.category==="shopping"));
        console.log(name,"OK, all eight tools and an additional protected category");
    } finally {await client.close()}
}
