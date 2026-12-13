// Click-to-play: only the thumbnail image shows until the reader clicks (no player, no YouTube script); then a youtube-nocookie player replaces the thumbnail.
document.querySelectorAll("a.play[data-video]").forEach(function (link) {
  link.addEventListener("click", function (event) {
    var id = link.getAttribute("data-video");
    if (!/^[A-Za-z0-9_-]{11}$/.test(id)) return;
    event.preventDefault();
    var frame = document.createElement("iframe");
    frame.src = "https://www.youtube-nocookie.com/embed/" + id + "?autoplay=1&rel=0";
    frame.title = link.getAttribute("aria-label") || "Video";
    frame.allow = "autoplay; encrypted-media; picture-in-picture; fullscreen";
    frame.setAttribute("allowfullscreen", "");
    frame.setAttribute("referrerpolicy", "strict-origin-when-cross-origin");
    frame.className = "player";
    link.replaceWith(frame);
  });
});
