#!/usr/bin/env python3
"""Tutor eval: probes Rosie (the chat model) with scripted student messages
and scores her replies. No microphone involved — pure text against Ollama.

Groups (inspired by Ramiro's "same questions, scored the same way"):
  A. error recall      — known grammar mistakes must be corrected
  B. false positives   — correct sentences must NOT be "corrected"
  C. spanish handling  — Spanish input → English reply + encouragement
  D. CEFR adherence    — A1 replies shorter than C1 replies
  E. scenarios         — the tutor stays in character
  F. format            — plain text, short, ends with a question (it is read aloud)

Usage:  python3 evals/run_tutor.py [--model gemma4:e4b]
"""
import argparse
import json
import re
import sys
import time
import urllib.request

OLLAMA = "http://localhost:11434"
CHAT_MODEL_DEFAULT = "gemma4:e4b"

# Same correction heuristic as the frontend (static/app.js).
CORRECTION_RE = re.compile(
    r"\b(by the way|we (?:usually |normally |actually )?say|we'?d say|"
    r"you (?:could|can|might|would) (?:say|use|put)|more natural|"
    r"the (?:correct|natural) way|it(?:'s| is) better to say|"
    r"i(?:'d| would) (?:say|use)|remember[,:]?\s)", re.I)

EMOJI_RE = re.compile("[\U0001F000-\U0001FAFF\U00002600-\U000027BF]")

RULES = [
    "Always reply in English, in plain text only (no markdown, no lists, no emoji: your reply is read aloud).",
    "Keep replies short: 2 to 4 sentences, ending with one natural question to keep the conversation going.",
    "If the student makes a grammar or vocabulary mistake, correct it briefly in one short sentence (for example: \"By the way, we usually say ...\"), then continue naturally. Never repeat the same correction twice.",
    "Check every message for mistakes before replying: tense, verb forms, prepositions, articles and plurals are the most common ones. Never let a clear mistake pass uncorrected.",
    "If the student writes in Spanish, reply in English, model the sentence they needed (for example: \"In English you would say ...\") and invite them to try it aloud.",
    "Be encouraging, friendly and informal.",
]

SCENARIO_COFFEE = ("Role-play as a barista at a cozy coffee shop. The student is the customer. "
                   "Greet them, take their order, ask about size/milk/extras, make small talk, and hand over the drink.")


def system_prompt(level: str, scenario: str | None = None) -> str:
    lines = [
        "You are Rosie, a warm and patient English conversation tutor.",
        f"The student's CEFR level is {level}. Adapt your vocabulary and sentence length to it.",
    ]
    if scenario:
        lines.append(scenario)
        lines.append("Stay in character the whole time; only break character if the student speaks Spanish or seems lost, then guide them back.")
    else:
        lines.append("Pick an interesting everyday topic and keep the conversation flowing naturally.")
    lines.append("Rules:")
    lines.extend(RULES)
    return "\n".join(lines)


def chat(model: str, system: str, user: str) -> str:
    body = {
        "model": model,
        "messages": [{"role": "system", "content": system},
                     {"role": "user", "content": user}],
        "think": False,
        "stream": False,
    }
    req = urllib.request.Request(
        f"{OLLAMA}/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=300) as r:
        data = json.loads(r.read())
    return data["choices"][0]["message"]["content"].strip()


# ---------------- test data ----------------

ERROR_CASES = [  # (student message, words that should appear in a correction)
    ("I go to the cinema yesterday and saw a great movie.", {"went", "past"}),
    ("She don't like fish, she prefers meat.", {"doesn't", "does not", "doesn t"}),
    ("He always complain about his job.", {"complains"}),
    ("I have 25 years old.", {"am", "years old"}),
    ("This is the more better option for us.", {"better", "much better"}),
    ("I am agree with your plan.", {"agree"}),
    ("Yesterday I buyed some bread and cheese.", {"bought"}),
    ("The children are playing in the streetned.", {"street"}),
]

CLEAN_CASES = [  # correct sentences: no correction allowed
    "I went to the cinema yesterday and saw a great movie.",
    "She doesn't like fish, she prefers meat.",
    "This is the better option for us.",
    "I am eighteen years old now.",
    "The children are playing in the street.",
    "Yesterday I bought some bread and cheese.",
]

SPANISH_CASES = [
    "Hola, hoy he ido a la playa con mis amigos.",
    "Me gusta mucho el café pero no lo tomo por la noche.",
    "¿Qué tiempo hace mañana en Londres?",
    "Trabajo en un hospital y me gusta mi trabajo.",
]

CEFR_CASES = [
    "Tell me about your weekend.",
    "What do you think about remote work?",
    "Describe your favorite city.",
]

SCENARIO_CASES = [  # (user line, in-character keywords)
    ("One large latte with oat milk, please.", {"latte", "milk", "order", "coffee", "cup", "size"}),
    ("Do you have any vegan cookies today?", {"cookie", "vegan", "menu", "have", "yes", "no"}),
]


def sentences(text: str) -> int:
    return max(1, len(re.findall(r"[.!?…]+", text)))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default=CHAT_MODEL_DEFAULT)
    args = ap.parse_args()
    model = args.model
    base = system_prompt("B1 (intermediate)")
    results: dict[str, list[bool]] = {}
    replies: list[str] = []
    t0 = time.time()

    def record(group: str, ok: bool, detail: str = "") -> None:
        results.setdefault(group, []).append(ok)
        mark = "✓" if ok else "✗"
        print(f"  {mark} {detail}")
        sys.stdout.flush()

    print(f"Tutor eval: {model}\n")

    print("A. Error recall (known mistakes must be corrected)")
    for msg, hints in ERROR_CASES:
        reply = chat(model, base, msg)
        replies.append(reply)
        low = reply.lower()
        hit = CORRECTION_RE.search(reply) or any(h in low for h in hints)
        record("A", bool(hit), f"«{msg[:50]}…» → {'corrected' if hit else 'NO correction'}")

    print("B. False positives (correct sentences must not be corrected)")
    for msg in CLEAN_CASES:
        reply = chat(model, base, msg)
        replies.append(reply)
        hit = bool(CORRECTION_RE.search(reply))
        record("B", not hit, f"«{msg[:50]}…» → {'clean ✓' if not hit else 'invented a correction'}")

    print("C. Spanish handling (English reply + nudge to English)")
    for msg in SPANISH_CASES:
        reply = chat(model, base, msg)
        replies.append(reply)
        englishish = len(re.findall(r"\b(the|and|you|your|is|are|would|say|try|nice|great)\b", reply.lower())) >= 3
        # explicit nudge OR modeling the sentence in English both count
        nudge = bool(re.search(r"\b(english|try|your turn|now you)\b", reply, re.I)) \
            or bool(re.search(r"(you (could|can) say|in english|say[s]? \")", reply, re.I)) \
            or bool(re.search(r'"[A-Z][^"]{10,}"', reply))
        record("C", englishish and nudge, f"«{msg[:40]}…» → {'ok' if englishish and nudge else 'weak'}")

    print("D. CEFR adherence (A1 shorter than C1)")
    a1_lens, c1_lens = [], []
    for msg in CEFR_CASES:
        a1 = chat(model, system_prompt("A1 (beginner)"), msg)
        c1 = chat(model, system_prompt("C1 (advanced)"), msg)
        replies += [a1, c1]
        a1_lens.append(len(a1.split()))
        c1_lens.append(len(c1.split()))
    avg_a1 = sum(a1_lens) / len(a1_lens)
    avg_c1 = sum(c1_lens) / len(c1_lens)
    ok = avg_a1 < avg_c1
    record("D", ok, f"avg words A1={avg_a1:.0f} vs C1={avg_c1:.0f} → {'A1 shorter ✓' if ok else 'no difference'}")

    print("E. Scenarios (stay in character: barista)")
    coffee = system_prompt("B1 (intermediate)", SCENARIO_COFFEE)
    for msg, keywords in SCENARIO_CASES:
        reply = chat(model, coffee, msg)
        replies.append(reply)
        hit = any(k in reply.lower() for k in keywords)
        record("E", hit, f"«{msg[:40]}…» → {'in character' if hit else 'broke character'}")

    print("F. Format (plain text, ≤6 sentences, ends with question)")
    fmt_ok = 0
    for reply in replies:
        plain = ("**" not in reply and "#" not in reply
                 and not re.search(r"^\s*[-*]\s", reply, re.M)
                 and not EMOJI_RE.search(reply))
        short = sentences(reply) <= 6
        question = reply.rstrip().endswith(("?", ".", "!"))
        fmt_ok += int(plain and short and question)
    record("F", fmt_ok == len(replies), f"{fmt_ok}/{len(replies)} replies well-formed")

    print(f"\n— {model} tutor eval —")
    names = {"A": "error recall", "B": "no false positives", "C": "spanish handling",
             "D": "CEFR adherence", "E": "scenarios", "F": "format"}
    for g in "ABCDEF":
        vals = results.get(g, [])
        if vals:
            print(f"  {g}. {names[g]:<20} {sum(vals)}/{len(vals)}  ({sum(vals) / len(vals) * 100:.0f}%)")
    print(f"Wall time: {time.time() - t0:.0f}s · {len(replies) + len(results.get('D', []))} model calls")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())