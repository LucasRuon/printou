const storageKey = "printou-language";
const controls = document.querySelector("#language");
const query = new URLSearchParams(location.search).get("lang");
let saved;
try {
  saved = localStorage.getItem(storageKey);
} catch {
  // Private browsing can block storage. The switch still works for this visit.
}

const browser = (navigator.languages[0] || navigator.language).toLowerCase().startsWith("pt") ? "pt" : "en";
const choice = query || saved;
const initial = ["pt", "en"].includes(choice) ? choice : browser;

function showLanguage(language) {
  const pt = language === "pt";
  document.documentElement.lang = pt ? "pt-BR" : "en";
  controls.setAttribute("aria-label", pt ? "Idioma" : "Language");
  document.querySelector('meta[name="description"]').content = pt
    ? "Capture, grave e anote a tela do Mac com um atalho. Grátis e de código aberto."
    : "Capture, record and annotate your Mac screen with one shortcut. Free and open source.";
  for (const element of document.querySelectorAll("[data-pt]")) {
    element.dataset.en ??= element.textContent;
    element.textContent = pt ? element.dataset.pt : element.dataset.en;
  }
  for (const image of document.querySelectorAll("img[data-alt]")) {
    image.dataset.en ??= image.alt;
    image.alt = pt ? image.dataset.alt : image.dataset.en;
    image.src = (pt ? "images/" : "images/en/") + image.src.split("/").pop();
  }
  for (const button of controls.querySelectorAll("button")) {
    button.setAttribute("aria-pressed", button.value === language);
  }
}

showLanguage(initial);
controls.hidden = false;
for (const button of controls.querySelectorAll("button")) {
  button.addEventListener("click", () => {
    const y = scrollY;
    // Preserve the last viewport even if the new text takes fewer lines.
    document.body.style.minHeight = (y + innerHeight) + "px";
    showLanguage(button.value);
    window.scrollTo(0, y);
    try {
      localStorage.setItem(storageKey, button.value);
    } catch {
      // No persistence when storage is disabled.
    }
    if (query) {
      const url = new URL(location.href);
      url.searchParams.set("lang", button.value);
      history.replaceState(null, "", url);
    }
  });
}

window.addEventListener("resize", () => document.body.style.removeProperty("min-height"));

const copy = document.querySelector("#copy");
copy.hidden = !navigator.clipboard;
copy.addEventListener("click", async () => {
  const command = document.querySelector(".terminal code");
  try {
    await navigator.clipboard.writeText(command.textContent);
    copy.textContent = document.documentElement.lang === "en" ? "Copied" : "Copiado";
    setTimeout(() => {
      copy.textContent = document.documentElement.lang === "en" ? copy.dataset.en : copy.dataset.pt;
    }, 1800);
  } catch {
    window.getSelection().selectAllChildren(command);
  }
});
