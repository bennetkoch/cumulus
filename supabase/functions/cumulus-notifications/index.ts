import { endpoint } from "../_shared/service.ts";
Deno.serve(endpoint("notification", (name) => Deno.env.get(name)));
