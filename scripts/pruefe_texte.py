"""Prüft, dass jeder deutsche Text der App eine englische Übersetzung mit denselben Platzhaltern hat und umgekehrt."""
import json
import pathlib
import re
import sys

ORDNER = pathlib.Path(__file__).resolve().parent.parent
quelle = "".join(p.read_text(encoding="utf-8") for p in (ORDNER / "Sources/App").rglob("*.swift"))
texte = {t.replace("\\n", "\n") for t in re.findall(r'\btr\("((?:[^"\\]|\\.)*)"', quelle)}
englisch = json.loads((ORDNER / "Localization/en.json").read_text(encoding="utf-8"))


def platzhalter(text):
    return re.findall(r"%[.\d]*[a-zA-Z@]", text)


fehler = [f"Übersetzung fehlt: {t}" for t in sorted(texte - englisch.keys())]
fehler += [f"Übersetzung ohne Text: {t}" for t in sorted(englisch.keys() - texte)]
fehler += [f"Platzhalter verschieden: {t}" for t, e in englisch.items() if platzhalter(t) != platzhalter(e)]
fehler += [f"Mittelpunkt oder Gedankenstrich: {t}" for t, e in englisch.items() if re.search("[·—–]", t + e)]
print("\n".join(fehler) or f"{len(texte)} Texte geprüft")
sys.exit(1 if fehler else 0)
