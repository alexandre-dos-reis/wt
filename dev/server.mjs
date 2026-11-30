// Demo: each app listens on PORT and reaches the others through their URL.
import { createServer } from "node:http";
const app = process.argv[2];
createServer(async (req, res) => {
  const body = {
    app,
    branch: process.env.APP_BRANCH,
    database: process.env.PGDATABASE,
    ports: Object.keys(process.env).filter((k) => /^(FRONT_|API_)?PORT$/.test(k)),
  };
  if (app === "front" && req.url !== "/health") {
    try {
      body.apiResponse = await (await fetch(process.env.API_URL)).json();
    } catch (e) {
      body.apiError = String(e.cause ?? e);
    }
  }
  res.setHeader("content-type", "application/json");
  res.end(JSON.stringify(body));
}).listen(Number(process.env.PORT), "127.0.0.1");
