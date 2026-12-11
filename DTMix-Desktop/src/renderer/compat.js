// Runs before app.js. DTMix's Word parser needs RegExp lookbehind and Unicode
// property escapes; WebKit only has them from Safari 16.4. On an older engine
// app.js cannot even be parsed, so explain what to update instead of showing
// an empty window.
(function () {
  try {
    new RegExp("(?<=a)b", "u");
    new RegExp("\\p{Ll}", "u");
    return;
  } catch (e) {
    // fall through
  }
  var root = document.getElementById("app");
  if (!root) return;
  var box = document.createElement("div");
  box.style.cssText =
    "max-width:560px;margin:80px auto;padding:24px 28px;border-radius:14px;background:#fff;" +
    "box-shadow:0 8px 30px rgba(0,0,0,.08);font:15px/1.6 -apple-system,'Segoe UI',sans-serif;color:#1f2937";
  var title = document.createElement("h2");
  title.textContent = "Cần cập nhật hệ điều hành để chạy DTMix";
  title.style.cssText = "margin:0 0 10px;font-size:20px";
  var body = document.createElement("p");
  body.textContent =
    "Trình hiển thị web của máy này quá cũ. Trên máy Mac, hãy cập nhật Safari lên bản 16.4 trở lên " +
    "(macOS 11 Big Sur trở lên: Cài đặt hệ thống → Cập nhật phần mềm). Trên Windows, hãy cài " +
    "Microsoft Edge WebView2 Runtime mới nhất.";
  box.appendChild(title);
  box.appendChild(body);
  root.appendChild(box);
})();
