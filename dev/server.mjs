// Démonstration : chaque app écoute sur PORT et joint les autres par leur URL.
import { createServer } from "node:http";
const app = process.argv[2];
createServer(async (req, res) => {
  const body = {
    app,
    branche: process.env.APP_BRANCH,
    base: process.env.PGDATABASE,
    ports: Object.keys(process.env).filter((k) => /^(FRONT_|API_)?PORT$/.test(k)),
  };
  if (app === "front" && req.url !== "/health") {
    try {
      body.reponseApi = await (await fetch(process.env.API_URL)).json();
    } catch (e) {
      body.erreurApi = String(e.cause ?? e);
    }
  }
  res.setHeader("content-type", "application/json");
  res.end(JSON.stringify(body));
}).listen(Number(process.env.PORT), "127.0.0.1");
