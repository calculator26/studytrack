/* /sample: the real Study Track, running on made-up data in your browser.
   Loaded before everything else on sample/index.html. Nothing here talks to
   the real database — backend.js is an in-memory stand-in, and whatever you
   log resets when the page reloads.

   It is always Sunday 18 October 2026, mid-afternoon: English is done,
   Maths is tomorrow, and the year group is on the clock. The clock starts at
   that moment each time the page loads and runs normally from there. */
(function () {
  const START = Date.UTC(2026, 9, 18, 4, 30, 0);      /* 3:30 pm in Sydney */
  const Real = Date;
  const shift = START - Real.now();
  class SampleDate extends Real {
    constructor(...a) { if (a.length) super(...a); else super(Real.now() + shift); }
    static now() { return Real.now() + shift; }
  }
  window.Date = SampleDate;

  /* the stand-in backend's settings: a full year group, thirty on the clock,
     no admin console, and the demo's cleaned-up names and chat */
  window.MOCK_QUERY = "?big=1&live=30&admin=0&sample=1";

  /* the daily recap pop-up is for real mornings: mark today's as seen */
  try {
    const d = new Date(), z = n => String(n).padStart(2, "0");
    localStorage.setItem("st.recap.00000000-0000-4000-8000-000000000001",
      d.getFullYear() + "-" + z(d.getMonth() + 1) + "-" + z(d.getDate()));
  } catch (e) { /* private window: the recap just shows */ }

  /* play.js welcomes a first visit with a "levels are new" card, and every
     visit to the sample is a first visit, so that one card closes itself the
     moment it opens. Level-ups and achievements earned by logging here still
     show. (Watched for, not patched out: the stand-in backend answers
     instantly, so the card can open while play.js is still loading.) */
  new MutationObserver(() => {
    const ov = document.getElementById("pl-cele");
    const k = ov && ov.classList.contains("on") && ov.querySelector(".pl-celek");
    if (k && /^New: levels/i.test(k.textContent.trim())) {
      const nice = ov.querySelector("[data-plclose]:not([data-plgo])");
      if (nice) nice.click();
    }
  }).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ["class"] });

  /* say so, quietly, so nobody mistakes the names for real students */
  document.addEventListener("DOMContentLoaded", () => {
    const tag = document.createElement("div");
    tag.textContent = "Sample data · names are made up";
    tag.style.cssText = "position:fixed;left:12px;bottom:12px;z-index:9999;padding:6px 11px;" +
      "border-radius:999px;background:rgba(18,22,28,.82);color:#fff;font:600 11.5px/1.2 system-ui,sans-serif;" +
      "letter-spacing:.01em;pointer-events:none";
    document.body.appendChild(tag);
  });
})();
