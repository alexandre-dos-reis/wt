// Everything here comes from the environment wt generated, so the same file
// serves the main checkout and every branch.
export default {
  server: {
    port: Number(process.env.PORT),
    // Vite rejects unknown Host headers, and behind the edge the Host is the
    // branch hostname. This is the single most common "blocked request" cause.
    allowedHosts: [process.env.DOMAIN],
    // The browser reaches us at the edge on :443 over TLS, while vite itself
    // listens on a plain port behind two proxies — so the HMR client has to be
    // told where to dial rather than inferring it.
    hmr: { protocol: "wss", host: process.env.DOMAIN, clientPort: 443 },
  },
};
