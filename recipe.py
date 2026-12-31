"""Recipe drafts and lossless display-time portion adjustments."""
import re
from fractions import Fraction
from urllib.parse import urlsplit, parse_qs

VULGAR = dict(zip("¼½¾⅓⅔⅛⅜⅝⅞⅕⅖⅗⅘⅙⅚", "1/4 1/2 3/4 1/3 2/3 1/8 3/8 5/8 7/8 1/5 2/5 3/5 4/5 1/6 5/6".split()))
NUMBER = rf"(?:\d+\s+\d+/\d+|\d+/\d+|\d*[{''.join(VULGAR)}]|\d+(?:[.,]\d+)?)"
AMOUNT = re.compile(rf"^({NUMBER})(?:\s*(?:-|–|—|to\b)\s*({NUMBER}))?", re.I)
YIELD = re.compile(r"\b(?:serves|servings?|yield)\s*[:=-]?\s*(\d+)\b|\b(\d+)\s+(?:servings?|people|portions?)\b", re.I)
METHOD = re.compile(r"^(?:instructions?|directions?|method|preparation|steps?|how to (?:make|prepare)|procedure|process)\b", re.I)
ACTION = re.compile(r"^(?:add|mix|whisk|stir|combine|fold|chop|slice|dice|melt|pour|bake|heat|preheat|fry|cook|season|place|put|bring|simmer|boil|blend|serve|drain|grill|roast|transfer|cover|cut|wash|peel|toss|let|roll|knead|beat|garnish|saute|sauté)\b", re.I)
END = re.compile(r"^(?:nutrition|macros|subscribe|follow|comment|equipment links|music|social media|calories|notes?\b|tips?\b|save this|https?://|@|#)", re.I)
YIELD_RANGE = re.compile(r"\b(?:\d+\s*(?:to|[-–—])\s*\d+\s+(?:servings?|people|portions?)|(?:serves|yield)\s*:?\s*\d+\s*(?:to|[-–—])\s*\d+)\b", re.I)


def canonical(link):
    link = link.strip()
    urls = re.findall(r'https?://[^\s<>"“”]+', link, re.I)
    if len(urls) > 1:
        raise ValueError("Paste one recipe link at a time.")
    if urls:
        link = urls[0].rstrip(".,!;:)]}'")
    parts = urlsplit(link)
    host = (parts.hostname or "").removeprefix("www.").removeprefix("m.")
    path = parts.path.strip("/").split("/")
    if parts.scheme == "https":
        if host in ("youtube.com", "youtu.be"):
            video = ""
            if host == "youtu.be":
                video = path[0]
            elif path == ["watch"]:
                video = parse_qs(parts.query).get("v", [""])[0]
            elif path[0] in ("shorts", "live", "embed") and len(path) > 1:
                video = path[1]
            if re.fullmatch(r"[\w-]{11}", video, re.ASCII):
                return "https://www.youtube.com/watch?v=" + video
        if host == "instagram.com" and path[0] == "share":
            if len(path) == 2 or (len(path) == 3 and path[1] in ("reel", "p")):
                if re.fullmatch(r"[\w-]{5,64}", path[-1], re.ASCII):
                    return "https://www.instagram.com/" + "/".join(path)
        if host == "instagram.com" and path[0] in ("p", "reel", "reels", "tv") and len(path) > 1:
            if re.fullmatch(r"[\w-]{5,24}", path[1], re.ASCII):
                return f"https://www.instagram.com/reel/{path[1]}/"
    raise ValueError("Paste an HTTPS YouTube video, Short, Instagram post, Reel or share link.")


def amount(raw):
    if raw[-1] in VULGAR:
        return int(raw[:-1] or 0) + Fraction(VULGAR[raw[-1]])
    return sum(Fraction(part.replace(",", ".")) for part in raw.split())


def pretty(value):
    whole, rest = divmod(value, 1)
    if not rest:
        return str(whole)
    return (f"{whole} " if whole else "") + str(rest)


def scale(line, ratio):
    if ratio == 1:
        return line
    def adjust(part):
        match = AMOUNT.match(part.lstrip())
        if not match:
            return part
        try:
            parts = [pretty(amount(x) * ratio) for x in match.groups() if x]
        except (ValueError, ZeroDivisionError):
            return part
        return part[:len(part)-len(part.lstrip())] + "–".join(parts) + part.lstrip()[match.end():]
    return "".join(adjust(part) for part in re.split(r"([|+])", line))


def grocery_items(sources):
    """Combine only matching units and ingredient descriptions across recipes."""
    groups = {}
    for source in sources:
        for raw in source["lines"]:
            line = raw.strip()
            if not line:
                continue
            match = AMOUNT.match(line)
            tail = line[match.end():].strip() if match else ""
            if source.get("manual") or not tail or match[2] or "|" in line or "+" in line:
                match = None
            if match:
                try:
                    quantity = amount(match[1])
                except (ValueError, ZeroDivisionError):
                    match = None
            if match:
                description = re.sub(r"^(cups|tablespoons|teaspoons|ounces|pounds|grams|liters)\b",
                                     lambda m: m[0][:-1], tail.casefold())
                key = ("quantity", description)
            elif source.get("manual"):
                key = ("manual", line.casefold())
            else:
                key = ("text", line.casefold())
            if key not in groups:
                groups[key] = dict(text=line, sources=[], total=0, extraIds=[])
            item = groups[key]
            if source.get("manual"):
                item["extraIds"].append(source["id"])
            if match:
                item["total"] += quantity
                item["text"] = pretty(item["total"]) + " " + tail
            if source["title"] not in item["sources"]:
                item["sources"].append(source["title"])
    result = {}
    for item in groups.values():
        row = result.setdefault(item["text"], dict(text=item["text"], sources=[], extraIds=[]))
        row["sources"].extend(item["sources"])
        row["extraIds"].extend(item["extraIds"])
    return list(result.values())


def parse(text):
    items, steps = [], []
    servings = 0
    mode = ""
    for raw in text.splitlines():
        line = raw.strip().lstrip("*•-–✓✔ \t")
        label = re.sub(r"^[^\w]+", "", line)
        if not label or "http" in line or line.startswith(("#","@")):
            continue
        if YIELD_RANGE.search(label):
            if not label.lower().startswith("ingredient"):
                continue
        elif found := YIELD.search(label):
            servings = servings or int(found[1] or found[2])
            if not label.lower().startswith("ingredient"):
                continue
        if re.match(r"^(?:ingredients?|what you(?:'ll)? need)\b", label, re.I):
            mode = "items"
            continue
        if METHOD.match(label):
            mode = "steps"
            continue
        if END.match(label):
            mode = ""
            continue
        if re.match(r"^for (?:the )?.+:$", label, re.I):
            mode = "items"
            continue
        if label.endswith(":"):
            continue
        numbered = re.match(r"^(?:step\s*)?\d+[.)]\s+", line, re.I)
        if numbered and (mode == "steps" or ACTION.match(line[numbered.end():])
                         or (items and re.match(r"^1[.)]\s+[A-Z]", line))):
            line = line[numbered.end():]
            mode = "steps"
        elif ACTION.match(line) and (items or mode == "steps"):
            mode = "steps"
        if mode == "steps":
            steps.append(line)
        elif mode == "items" or (AMOUNT.match(line) and not re.match(
                r"^\d+([:.]\d+|,\d{3}|\s*(?:kcal|minutes?|mins?|seconds?|hours?|°|calories|%))", line, re.I)):
            items.append(line)
        elif items and re.match(r"^(?:pinch|some|salt|pepper|oil|butter)\b", line, re.I):
            items.append(line)
    return dict(ingredients="\n".join(items), steps="\n".join(steps), servings=servings)
