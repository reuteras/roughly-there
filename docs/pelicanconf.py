"""Pelican settings for the site at roughlythere.app. Build with `make publish`."""

from typing import Any
from xml.etree.ElementTree import Element

from markdown import Markdown
from markdown.extensions import Extension
from markdown.extensions.toc import slugify_unicode
from markdown.treeprocessors import Treeprocessor
from pelican.plugins import signals  # type: ignore[import-untyped]
from pelican.settings import DEFAULT_CONFIG  # type: ignore[import-untyped]
from pelican.urlwrappers import Category  # type: ignore[import-untyped]

SITENAME = "Roughly There"
# Where the site is published, for canonical and social media addresses.
# Change it if you run your own copy.
SITE_ORIGIN = "https://roughlythere.app"
# Links in the text, and in the feeds, get the whole address, since a feed is read elsewhere.
# `make serve` uses localhost instead.
SITEURL = SITE_ORIGIN
RELATIVE_URLS = False
DESCRIPTION = {
    "en": "Know where the other is, on equal terms.",
    "sv": "Vet var den andra är, på lika villkor.",
}

# Every Markdown file in this folder is a page, saved at its own path without .html, as Cloudflare
# serves it: guide.md becomes /guide, sv/guide.md becomes /sv/guide.
PATH = "."
# "" and not ".", or PAGE_EXCLUDES matches nothing.
PAGE_PATHS = [""]
# News posts, named by date: news/2026-12-26-news-feed.md becomes /news/2026-12-26-news-feed.
# The date in the name is the post's date. A post has the same name in both languages.
ARTICLE_PATHS = ["news", "sv/news"]
# An empty CATEGORY_SAVE_AS means no page for the category.
_CATEGORY_SETTINGS = {**DEFAULT_CONFIG, "CATEGORY_SAVE_AS": ""}
EXTRA_PATH_METADATA = {
    "news": {"category": Category("News", _CATEGORY_SETTINGS)},
    "sv/news": {"category": Category("Nyheter", _CATEGORY_SETTINGS)},
}
AUTHOR = SITENAME
# Folders and files that are not pages. Pelican matches these names at any depth.
IGNORE_FILES = [".#*", "__pycache__", ".venv", "output", "theme"]
PAGE_EXCLUDES = ["assets", ".well-known", *ARTICLE_PATHS]
READERS = {"html": None, "rst": None}
PATH_METADATA = r"(?P<slug>.*)\.md"
PAGE_URL = "{slug}"
PAGE_SAVE_AS = "{slug}.html"
ARTICLE_URL = PAGE_URL
ARTICLE_SAVE_AS = PAGE_SAVE_AS
THEME = "theme"
THEME_STATIC_PATHS: list[str] = []
# Copied as they are. _headers and _redirects are for Cloudflare.
STATIC_PATHS = ["assets", ".well-known", "pgp-key.txt", "_headers", "_redirects"]
OUTPUT_PATH = "output"
DELETE_OUTPUT_DIRECTORY = True

# One feed for each language, which is what the categories are for: news.atom.xml and
# nyheter.atom.xml. No other feeds, and no pages for tags, categories or authors.
CATEGORY_FEED_ATOM = "feeds/{slug}.atom.xml"
DIRECT_TEMPLATES: list[str] = []
FEED_ALL_ATOM = None
TRANSLATION_FEED_ATOM = None
AUTHOR_FEED_ATOM = None
AUTHOR_FEED_RSS = None
# The whole post is in the feed, so no summary cut off in the middle.
SUMMARY_MAX_LENGTH = None
for _kind in ("TAG", "TAGS", "CATEGORY", "CATEGORIES", "AUTHOR", "AUTHORS", "ARCHIVES"):
    globals()[f"{_kind}_SAVE_AS"] = ""
PLUGINS: list[str] = []
TIMEZONE = "Europe/Stockholm"
DEFAULT_LANG = "en"


def _identify_feed(_context: object, feed: Any) -> None:
    """Give each feed its own id and news page. Pelican uses the start page for all of them."""
    swedish = feed.feed["feed_url"].endswith("/nyheter.atom.xml")
    feed.feed["id"] = feed.feed["feed_url"]
    feed.feed["link"] = f"{SITE_ORIGIN}{'/sv' if swedish else ''}/news"
    feed.feed["language"] = "sv" if swedish else "en"


signals.feed_generated.connect(_identify_feed)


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
