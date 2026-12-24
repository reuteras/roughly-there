"""Pelican settings for the site at roughlythere.app. Build with `make publish`."""

from xml.etree.ElementTree import Element

from markdown import Markdown
from markdown.extensions import Extension
from markdown.extensions.toc import slugify_unicode
from markdown.treeprocessors import Treeprocessor

SITENAME = "Roughly There"
# Where the site is published, for canonical and social media addresses.
# Change it if you run your own copy.
SITE_ORIGIN = "https://roughlythere.app"
# Links between pages start at the root, such as /guide.
SITEURL = ""
RELATIVE_URLS = False
DESCRIPTION = {
    "en": "Know where the other is, on equal terms.",
    "sv": "Vet var den andra är, på lika villkor.",
}

# Every Markdown file in this folder is a page, saved at its own path without .html, as Cloudflare
# serves it: guide.md becomes /guide, sv/guide.md becomes /sv/guide.
PATH = "."
PAGE_PATHS = ["."]
ARTICLE_PATHS: list[str] = []
# Folders and files that are not pages. Pelican matches these names at any depth.
IGNORE_FILES = [".#*", "__pycache__", ".venv", "output", "theme"]
PAGE_EXCLUDES = ["assets", ".well-known"]
READERS = {"html": None, "rst": None}
PATH_METADATA = r"(?P<slug>.*)\.md"
PAGE_URL = "{slug}"
PAGE_SAVE_AS = "{slug}.html"
THEME = "theme"
THEME_STATIC_PATHS: list[str] = []
# Copied as they are. _headers and _redirects are for Cloudflare.
STATIC_PATHS = ["assets", ".well-known", "pgp-key.txt", "_headers", "_redirects"]
OUTPUT_PATH = "output"
DELETE_OUTPUT_DIRECTORY = True

# Only pages: no blog, feeds, tags, categories or authors.
DIRECT_TEMPLATES: list[str] = []
FEED_ALL_ATOM = None
CATEGORY_FEED_ATOM = None
TRANSLATION_FEED_ATOM = None
AUTHOR_FEED_ATOM = None
AUTHOR_FEED_RSS = None
for _kind in ("TAG", "TAGS", "CATEGORY", "CATEGORIES", "AUTHOR", "AUTHORS", "ARCHIVES"):
    globals()[f"{_kind}_SAVE_AS"] = ""
PLUGINS: list[str] = []
TIMEZONE = "Europe/Stockholm"
DEFAULT_LANG = "en"


class _GitHubMarkdown(Treeprocessor):
    """Two things GitHub does with the pages' Markdown, which Python-Markdown does not.

    Links to other pages, such as guide.md, become Pelican's {filename}guide.md. The pages link
    to each other's .md files so that the links also work on GitHub. Pelican then replaces them
    with the page's address, and warns about a link to a page that does not exist.

    List items that start with [ ] or [x] become checkboxes, as task lists on GitHub.
    """

    def run(self, root: Element) -> None:
        for link in root.iter("a"):
            href = link.get("href", "")
            path = href.split("#", 1)[0]
            if path.endswith(".md") and ":" not in path and not path.startswith("/"):
                link.set("href", "{filename}" + href)
        for parent in root.iter("ul"):
            for item in parent.findall("li"):
                text = item.text or ""
                if text[:4] not in ("[ ] ", "[x] ", "[X] "):
                    continue
                box = Element("input", type="checkbox", disabled="disabled")
                box.set("class", "task-list-item-checkbox")
                if text[1] != " ":
                    box.set("checked", "checked")
                item.text, box.tail = None, text[4:]
                item.insert(0, box)
                item.set("class", "task-list-item")
                parent.set("class", "task-list")


class GitHubMarkdown(Extension):
    """Registers _GitHubMarkdown with Markdown."""

    def extendMarkdown(self, md: Markdown) -> None:
        md.treeprocessors.register(_GitHubMarkdown(md), "github_markdown", 0)


MARKDOWN = {
    "extensions": [GitHubMarkdown()],
    "extension_configs": {
        "markdown.extensions.extra": {},
        "markdown.extensions.meta": {},
        "markdown.extensions.smarty": {},
        # Heading ids keep letters such as å, ä and ö, as on GitHub:
        # "Så fungerar det" is så-fungerar-det.
        "markdown.extensions.toc": {"slugify": slugify_unicode},
    },
    "output_format": "html5",
}
