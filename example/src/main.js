// COLOUR is what the demo branches actually edit, so what you see in the
// browser proves you are looking at that branch's code and not just its
// environment. The slug beside it comes from the environment wt generated.
const COLOUR = "#333333";

const branch = import.meta.env.VITE_WT_SLUG ?? "unknown";
document.querySelector("main").innerHTML = `
  <h1>${branch}</h1>
  <p>served at <code>${location.host}</code></p>
`;
document.body.style.cssText =
  `background:${COLOUR};color:#fff;font:16px/1.5 system-ui;display:grid;` +
  `place-content:center;height:100vh;margin:0;text-align:center`;
