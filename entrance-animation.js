/* ============================================================
 * Spotify Signature v1.1.0 — IRIS + WAVE ENTRANCE (module)
 * Standalone reference copy of the entrance lifecycle logic the
 * extension runs inline (beginEntrance/clearEntrance in
 * spotify-signature.js). demo-standalone.html inlines this exact text.
 *
 *   SigEntrance.begin(root, origin)    -> dispose()
 *     - origin: {x, y} client coords of the click that opens the mode
 *       (fallback: bottom center) — the iris grows out of that point
 *     - writes --ent-x/--ent-y (element-local %) and --ent-d (ms,
 *       130 + normalized distance × 480) on the wave actors
 *       (.sig-cover-wrap, the meta rows, .sig-lyrics-col)
 *     - adds the transient .sig-enter-wave (row ripple) and drops it
 *       after ~2s, or instantly on skip
 *     - any click during the entrance (capture phase, the click
 *       continues to its target) = instant skip: .sig-enter-skip on
 *       root, the wave class removed
 *     - dispose() cancels the timer/listener and clears the classes
 *   Reduced motion: no machinery at all (the CSS media query shows
 *   everything in its resting style instantly).
 * ============================================================ */
(function (global) {
    "use strict";

    var ENTER_WAVE_SPEED_MS = 480; // dist(diagonal) → extra delay
    var ENTER_LISTEN_MS = 2050;    // last ripple ends ≈1.6s (+ margin)

    function begin(root, origin) {
        dispose(root); // clear a previous run first — it bumps the seq
        root.__enterSeq = (root.__enterSeq || 0) + 1;
        var mySeq = root.__enterSeq; // captured AFTER the bump, or skip() would never match

        var reduced =
            typeof global.matchMedia === "function" &&
            global.matchMedia("(prefers-reduced-motion: reduce)").matches;

        var rect = root.getBoundingClientRect();
        var ox = rect.width / 2;
        var oy = rect.height; // fallback: bottom center
        // v1.2.0 FIX: BOTH axes are type-checked — {x:100} without y
        // produced oy = NaN → "--ent-y: NaN%" → the clip-path var() went
        // invalid and the iris silently vanished
        if (origin && typeof origin.x === "number" && typeof origin.y === "number") {
            ox = origin.x - rect.left;
            oy = origin.y - rect.top;
        }
        ox = Math.min(Math.max(ox, 0), rect.width);
        oy = Math.min(Math.max(oy, 0), rect.height);
        root.style.setProperty("--ent-x", ((ox / (rect.width || 1)) * 100).toFixed(2) + "%");
        root.style.setProperty("--ent-y", ((oy / (rect.height || 1)) * 100).toFixed(2) + "%");

        var diag = Math.hypot(rect.width, rect.height) || 1;
        var actors = root.querySelectorAll(
            ".sig-cover-wrap, .sig-meta-title-row, .sig-meta-artists-row, .sig-meta-album, .sig-lyrics-col"
        );
        for (var i = 0; i < actors.length; i++) {
            var r = actors[i].getBoundingClientRect();
            var cx = r.left + r.width / 2 - rect.left;
            var cy = r.top + r.height / 2 - rect.top;
            var d = Math.hypot(cx - ox, cy - oy) / diag;
            actors[i].style.setProperty("--ent-d", Math.round(130 + d * ENTER_WAVE_SPEED_MS) + "ms");
        }

        if (reduced) return function () {};

        var timer = null;
        function skip() {
            if (root.__enterSeq !== mySeq) return;
            root.classList.add("sig-enter-skip");
            root.classList.remove("sig-enter-wave");
            root.removeEventListener("click", skip, true);
        }
        root.classList.add("sig-enter-wave");
        root.addEventListener("click", skip, true);
        timer = setTimeout(function () {
            // v1.2.0 FIX: the timeout callback is seq-guarded like skip().
            // Without the guard a STALE timer from run N fired mid-run N+1
            // (begin() bumps the seq but cannot reach the previous run's
            // timer) and stripped .sig-enter-wave while the new wave was
            // still rippling — rows whose delay had not elapsed never
            // animated. The extension's inline copy has had this guard all
            // along; the standalone module dropped it.
            if (root.__enterSeq !== mySeq) return;
            root.classList.remove("sig-enter-wave");
            root.removeEventListener("click", skip, true);
        }, ENTER_LISTEN_MS);

        return function disposeRun() {
            if (root.__enterSeq !== mySeq) return;
            if (timer) clearTimeout(timer);
            root.classList.remove("sig-enter-wave");
            root.classList.remove("sig-enter-skip");
            root.removeEventListener("click", skip, true);
        };
    }

    function dispose(root) {
        root.__enterSeq = (root.__enterSeq || 0) + 1; // stale callbacks no-op
        root.classList.remove("sig-enter-wave");
        root.classList.remove("sig-enter-skip");
    }

    global.SigEntrance = { begin: begin, dispose: dispose };
})(typeof window !== "undefined" ? window : this);
