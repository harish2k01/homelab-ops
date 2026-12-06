// On phones, tables are shown as stacked cards (see stylesheets/extra.css).
// Copy each column's header onto its cells so every value keeps its label.
function labelTableCells() {
  document.querySelectorAll(".md-typeset table:not([class])").forEach((table) => {
    const headers = [...table.querySelectorAll("thead th")].map((th) => th.textContent.trim());
    if (!headers.length) return;
    // Tables with blank headers are name/value lists: shown as rows, not cards.
    if (headers.every((h) => !h)) {
      table.setAttribute("data-kv", "");
      return;
    }
    table.querySelectorAll("tbody tr").forEach((row) => {
      [...row.children].forEach((cell, i) => {
        if (headers[i]) cell.setAttribute("data-label", headers[i]);
      });
    });
  });
}

// Runs on every page, including pages loaded by instant navigation.
if (typeof document$ !== "undefined") {
  document$.subscribe(labelTableCells);
} else {
  document.addEventListener("DOMContentLoaded", labelTableCells);
}
