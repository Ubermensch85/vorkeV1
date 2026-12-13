#!/usr/bin/env python3
"""
Smistamento automatico media completati da Transmission per Plex e Jellyfin.
- Sposta file reali tramite `transmission-remote --move` (fallback `shutil.move`)
  così da mantenere il seeding ed evitare symlink problematici con Samba/Jellyfin.
- Organizza le Serie TV in `SerieTV/<Titolo Serie>/Stagione XX/` con fuzzy-matching
  sulle cartelle esistenti (e su Plex se attivo).
- Aggiorna i permessi di gruppo/lettura per Plex, Jellyfin e Samba.
"""
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET

PLEX_URL = os.environ.get("PLEX_HOST", "http://127.0.0.1:32400")
PLEX_TOKEN = os.environ.get("PLEX_TOKEN", "")

FILM_DIR = "/home/ubermensch/Scaricati/Film"
SERIE_DIR = "/home/ubermensch/Scaricati/SerieTV"
SECTION_FILM = 5
SECTION_SERIE = 7

PATTERNS = [
    r"\bS\d{1,2}(?:E\d{1,2})?\b",
    r"\b\d{1,2}x\d{1,2}\b",
    r"\bseason[\s\._-]*\d{1,2}\b",
    r"\bstagione[\s\._-]*\d{1,2}\b",
    r"\bepisodi?o?[\s\._-]*\d{1,2}\b",
]
REGEX_TV = re.compile("|".join(PATTERNS), re.IGNORECASE)

VIDEO_EXTS = {".mkv", ".mp4", ".avi", ".mov", ".m4v", ".ts", ".wmv"}


def is_tv_show(name, full_path):
    if REGEX_TV.search(name):
        return True
    if os.path.isdir(full_path):
        for _, _, files in os.walk(full_path):
            video_count = 0
            for f in files:
                if REGEX_TV.search(f):
                    return True
                if os.path.splitext(f)[1].lower() in VIDEO_EXTS:
                    video_count += 1
            if video_count > 1:
                return True
    return False


def normalize_key(text):
    """Alphanumeric lowercase key for fuzzy matching show names."""
    return re.sub(r"[^a-z0-9]+", "", text.lower())


def sanitize_dirname(name):
    """Make a clean filesystem folder name."""
    s = name.replace(":", " - ").replace("/", " ").replace("\\", " ")
    s = re.sub(r'[*?"<>|]', "", s)
    s = re.sub(r"\s+", " ", s).strip(" .-_")
    return s


def extract_season_number(text):
    patterns = [
        r"\bS(\d{1,2})(?:E\d{1,2})?\b",
        r"\b(\d{1,2})x\d{1,2}\b",
        r"\b(?:season|stagione)[\s\._-]*(\d{1,2})\b",
    ]
    for pat in patterns:
        m = re.search(pat, text, re.IGNORECASE)
        if m:
            return int(m.group(1))
    return None


def extract_show_name(raw_name):
    base = raw_name
    for ext in VIDEO_EXTS:
        if base.lower().endswith(ext):
            base = base[: -len(ext)]
            break

    s = re.sub(r"[\._]+", " ", base).strip()

    m = re.search(
        r"\b(?:s\d{1,2}(?:e\d{1,2})?|\d{1,2}x\d{1,2}|season\s*\d{1,2}|stagione\s*\d{1,2})\b",
        s,
        re.IGNORECASE,
    )
    if m:
        s = s[: m.start()].strip()

    tags = [
        r"\b(?:1080p|720p|2160p|4k|bluray|bdrip|webrip|web-dl|webdl|nfrip|amzn|sky|h264|h265|x264|x265|hevc|aac|ac3|ddp5\.1|dts|ita|italian|italiano|eng|sub)\b.*",
        r"-\s*(?:pir8|dd-crew|dragon|fhc|wrm|mem|gp).*$",
        r"[\(\[]?\b(19\d\d|20\d\d)\b[\)\]]?",
    ]
    for tag in tags:
        s = re.sub(tag, "", s, flags=re.IGNORECASE).strip()

    s = re.sub(r"[\s\-]+$", "", s).strip()
    s = re.sub(r"\s+", " ", s).strip()
    if not s:
        return "Serie TV"

    if s.islower() or s.isupper():
        s = s.title()
    return sanitize_dirname(s)


def get_plex_show_titles():
    """Fetch existing TV show titles from Plex if configured and running."""
    if not PLEX_TOKEN or PLEX_TOKEN == "YOUR_PLEX_TOKEN":
        return []
    titles = []
    try:
        url = f"{PLEX_URL}/library/sections/{SECTION_SERIE}/all?X-Plex-Token={PLEX_TOKEN}"
        with urllib.request.urlopen(url, timeout=2) as resp:
            root = ET.fromstring(resp.read())
        for el in root.findall("Directory"):
            t = el.get("title")
            if t:
                titles.append(t)
    except Exception:
        pass
    return titles


def resolve_tv_dest_dir(torrent_name, source_path):
    raw_show = extract_show_name(torrent_name)
    raw_key = normalize_key(raw_show)

    season = extract_season_number(torrent_name)
    if season is None and os.path.isdir(source_path):
        seasons = set()
        for _, _, files in os.walk(source_path):
            for f in files:
                if os.path.splitext(f)[1].lower() in VIDEO_EXTS:
                    s = extract_season_number(f)
                    if s is not None:
                        seasons.add(s)
        if len(seasons) == 1:
            season = next(iter(seasons))

    chosen_folder = None
    if os.path.isdir(SERIE_DIR) and raw_key:
        for entry in sorted(os.listdir(SERIE_DIR)):
            full = os.path.join(SERIE_DIR, entry)
            if os.path.isdir(full) and normalize_key(entry) == raw_key:
                chosen_folder = entry
                break

    if not chosen_folder and raw_key:
        for plex_title in get_plex_show_titles():
            if normalize_key(plex_title) == raw_key:
                chosen_folder = sanitize_dirname(plex_title)
                break

    if not chosen_folder:
        chosen_folder = raw_show

    show_dir = os.path.join(SERIE_DIR, chosen_folder)
    dest_dir = os.path.join(show_dir, f"Stagione {season:02d}") if season is not None else show_dir

    os.makedirs(dest_dir, exist_ok=True)
    for d in (show_dir, dest_dir):
        try:
            os.chmod(d, 0o775)
        except Exception:
            pass

    return dest_dir


def plex_refresh(section_id):
    if not PLEX_TOKEN or PLEX_TOKEN == "YOUR_PLEX_TOKEN":
        return
    try:
        url = f"{PLEX_URL}/library/sections/{section_id}/refresh?X-Plex-Token={PLEX_TOKEN}"
        with urllib.request.urlopen(url, timeout=2):
            pass
    except Exception as e:
        print(f"[Plex] Refresh saltato (servizio non raggiungibile): {e}", file=sys.stderr)


def main():
    if len(sys.argv) >= 3:
        torrent_dir = sys.argv[1]
        torrent_name = sys.argv[2]
        torrent_id = sys.argv[3] if len(sys.argv) > 3 and sys.argv[3] else None
        source_path = os.path.join(torrent_dir, torrent_name)
    elif len(sys.argv) == 2:
        source_path = os.path.abspath(sys.argv[1])
        torrent_name = os.path.basename(source_path)
        torrent_id = None
    else:
        torrent_dir = os.environ.get("TR_TORRENT_DIR")
        torrent_name = os.environ.get("TR_TORRENT_NAME")
        torrent_id = os.environ.get("TR_TORRENT_ID")
        if not torrent_dir or not torrent_name:
            print(f"Usage: {sys.argv[0]} <torrent_dir_or_path> [torrent_name] [torrent_id]", file=sys.stderr)
            sys.exit(1)
        source_path = os.path.join(torrent_dir, torrent_name)

    if not os.path.exists(source_path):
        print(f"Error: {source_path} does not exist", file=sys.stderr)
        sys.exit(1)

    real_source = os.path.realpath(source_path)
    if real_source.startswith(os.path.realpath(FILM_DIR)):
        is_tv = False
        dest_dir = FILM_DIR
    elif real_source.startswith(os.path.realpath(SERIE_DIR)):
        is_tv = True
        dest_dir = resolve_tv_dest_dir(torrent_name, source_path)
    else:
        is_tv = is_tv_show(torrent_name, source_path)
        dest_dir = resolve_tv_dest_dir(torrent_name, source_path) if is_tv else FILM_DIR

    section_id = SECTION_SERIE if is_tv else SECTION_FILM
    category = "SerieTV" if is_tv else "Film"
    dest_path = os.path.join(dest_dir, torrent_name)

    if os.path.realpath(source_path) == os.path.realpath(dest_path):
        print(f"{source_path} is already in final destination folder.")
    else:
        print(f"Classified as {category} -> destination: {dest_dir}")
        os.makedirs(dest_dir, exist_ok=True)

        moved = False
        if torrent_id and shutil.which("transmission-remote"):
            print(f"Moving via transmission-remote -t {torrent_id} --move {dest_dir}...")
            res = subprocess.run(
                ["transmission-remote", "-t", str(torrent_id), "--move", dest_dir],
                capture_output=True,
                text=True,
            )
            if res.stdout.strip():
                print("transmission-remote:", res.stdout.strip())
            for _ in range(10):
                if os.path.exists(dest_path):
                    moved = True
                    break
                time.sleep(0.5)

        if not moved:
            print(f"Moving via filesystem move to {dest_path}...")
            shutil.move(source_path, dest_path)

    try:
        subprocess.run(["chmod", "-R", "u=rwX,g=rwX,o=rX", dest_path], check=False)
    except Exception as e:
        print(f"chmod error: {e}", file=sys.stderr)

    if os.path.exists("/usr/local/bin/optimize-mkv-audio.py") and shutil.which("mkvpropedit"):
        try:
            print("Running audio optimizer...")
            subprocess.run(["/usr/local/bin/optimize-mkv-audio.py", dest_path], check=False)
        except Exception as e:
            print(f"Audio optimizer error: {e}", file=sys.stderr)

    plex_refresh(section_id)
    print(f"CATEGORY={category}")


if __name__ == "__main__":
    main()
