// Show the layout named in the URL hash (#shot1, #shot2, #shot3, #tile, #marquee).
// For the 1400px marquee (wider than the screenshot tool allows), add "&half=1" or
// "&half=2" to shift the 1400px stage so each 700px half can be captured and stitched.
function show() {
  const [id, query = ''] = (location.hash.slice(1) || 'shot1').split('&');
  const half = /half=(\d)/.exec(query);
  for (const el of document.querySelectorAll('.layout')) {
    const on = el.id === id;
    el.style.display = on ? 'block' : 'none';
    if (on && half) {
      el.style.width = '1400px';
      el.style.height = '560px';
      el.style.left = half[1] === '2' ? '-700px' : '0';
    }
  }
}
window.addEventListener('hashchange', show);
show();
