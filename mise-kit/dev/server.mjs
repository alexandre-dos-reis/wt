// Serveur de démonstration : à remplacer par vos vraies applications.
import { createServer } from "node:http";
const app = process.argv[2];
const port = Number(process.env[`${app.toUpperCase()}_PORT`]);
createServer((req, res) => {
  res.setHeader("content-type", "application/json");
  res.end(JSON.stringify({
    app,
    branche: process.env.APP_SLUG,
    base: process.env.PGDATABASE,
    api: process.env.API_PUBLIC_URL,
  }));
}).listen(port, "127.0.0.1");
