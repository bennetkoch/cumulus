import { endpoint } from "../_shared/service.ts";
Deno.serve(endpoint("purchase", (name) => Deno.env.get(name)));
