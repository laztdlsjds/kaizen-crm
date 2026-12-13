"""
Generates the three synthetic source files for the Dojo Kaizen CRM.

Everything here is invented: names are random combinations of common Spanish
first names and surnames, email domains are reserved `.example` domains that
cannot belong to anybody, and phone numbers are random.

Defects are injected on purpose and counted exactly. The output is:
  data/cuotas.csv      membership software (quarterly fees)      -> has email + phone
  data/tienda.csv      online shop orders                         -> email only, no phone
  data/eventos.csv     paper/WhatsApp sign-ups (trial classes,
                       seminars, championships)                   -> phone only, NO email
  data/defects_injected.md   the ground-truth list of defects and their counts
  data/truth_rows.csv  which invented person really is behind each raw row
                       (used only to grade the identity resolution, never by the app)

Run:  python3 scripts/generate_data.py
The seed is fixed, so the files are identical every time.
"""
import csv
import random
import unicodedata
from datetime import date, timedelta
from pathlib import Path

SEED = 20261214
AS_OF = date(2026, 12, 14)          # data cut-off date, also stored in crm_settings
DATA_START = date(2024, 1, 1)       # the club changed membership software in Jan 2024
LAST_DAY = date(2026, 12, 12)

rnd = random.Random(SEED)
OUT = Path(__file__).resolve().parent.parent / "data"
OUT.mkdir(exist_ok=True)

FIRST = ["María", "Lucía", "Paula", "Laura", "Marta", "Sara", "Elena", "Carmen", "Ana", "Irene",
         "Andrea", "Claudia", "Nuria", "Raquel", "Beatriz", "Cristina", "Alicia", "Rocío", "Inés", "Julia",
         "Javier", "Daniel", "Pablo", "Sergio", "Alejandro", "David", "Adrián", "Álvaro", "Diego", "Mario",
         "Jorge", "Iván", "Rubén", "Óscar", "Andrés", "Hugo", "Marcos", "Víctor", "Raúl", "Gonzalo",
         "Tomás", "Ignacio", "Nicolás", "Héctor", "Samuel", "Lorena", "Noelia", "Silvia", "Patricia", "Jaime"]
LAST = ["García", "Fernández", "González", "Rodríguez", "López", "Martínez", "Sánchez", "Pérez", "Gómez",
        "Martín", "Jiménez", "Ruiz", "Hernández", "Díaz", "Moreno", "Muñoz", "Álvarez", "Romero", "Alonso",
        "Gutiérrez", "Navarro", "Torres", "Domínguez", "Vázquez", "Ramos", "Gil", "Ramírez", "Serrano",
        "Blanco", "Molina", "Morales", "Suárez", "Ortega", "Delgado", "Castro", "Ortiz", "Rubio", "Marín",
        "Sanz", "Núñez", "Iglesias", "Medina", "Garrido", "Cortés", "Castillo", "Santos", "Lozano", "Guerrero"]
CITIES = ["Madrid"] * 6 + ["Pozuelo de Alarcón", "Majadahonda", "Las Rozas", "Boadilla del Monte",
                           "Alcorcón", "Getafe", "Aravaca"]
DOMAINS = ["correo.example", "mail.example", "buzon.example", "post.example"]
WORK_DOMAINS = ["empresa.example", "consultora.example", "oficina.example"]

PLANS = [("Adulto", "135,00"), ("Competición", "165,00"), ("Defensa personal", "120,00")]
PRODUCTS = [("Judogi blanco", "judogi", "69.90"), ("Judogi azul competición", "judogi", "119.00"),
            ("Cinturón", "cinturon", "12.50"), ("Protector bucal", "protecciones", "9.90"),
            ("Rodilleras", "protecciones", "24.00"), ("Bolsa Kaizen", "bolsa", "34.90"),
            ("Camiseta Kaizen", "textil", "19.90"), ("Chanclas de tatami", "textil", "14.90")]
EVENTS_PAID = [("Seminario de katame-waza", "seminario", "35"), ("Seminario de defensa personal", "seminario", "30"),
               ("Open de Madrid", "campeonato", "25"), ("Liga interclubes", "campeonato", "20")]
BELTS = ["blanco", "amarillo", "naranja", "verde", "azul", "marrón", "negro"]


def ascii_lower(s):
    return "".join(c for c in unicodedata.normalize("NFKD", s) if not unicodedata.combining(c)).lower()


def rand_date(a, b):
    return a + timedelta(days=rnd.randint(0, (b - a).days))


used_emails, used_phones = set(), set()


def new_email(first, last, domains=DOMAINS):
    base = f"{ascii_lower(first)}.{ascii_lower(last)}".replace(" ", "")
    while True:
        suffix = "" if rnd.random() < 0.4 else str(rnd.randint(1, 99))
        e = f"{base}{suffix}@{rnd.choice(domains)}"
        if e not in used_emails:
            used_emails.add(e)
            return e


def new_phone():
    while True:
        p = rnd.choice("67") + "".join(str(rnd.randint(0, 9)) for _ in range(8))
        if p not in used_phones:
            used_phones.add(p)
            return p


# ---------------------------------------------------------------- people
people = []


def make_person(kind):
    first = rnd.choice(FIRST)
    l1, l2 = rnd.sample(LAST, 2)
    p = dict(pid=len(people) + 1, kind=kind, first=first, l1=l1, l2=l2, city=rnd.choice(CITIES),
             email=new_email(first, l1), phone=new_phone(), belt_i=0)
    people.append(p)
    return p


def full_name(p, short=False):
    return f"{p['first']} {p['l1']}" if short else f"{p['first']} {p['l1']} {p['l2']}"


# kinds
for _ in range(30): make_person("member_old")        # joined 2022-2023 (consent collected long ago)
for _ in range(95): make_person("member_new")        # joined 2024-2026
for _ in range(110): make_person("prospect")         # trial class, never paid a fee
for _ in range(45): make_person("shop_only")         # buy gear online, never trained here
for _ in range(35): make_person("external")          # come to seminars/championships from other clubs

members = [p for p in people if p["kind"].startswith("member")]

# ---------------------------------------------------------------- raw rows (clean first, defects after)
cuotas, tienda, eventos = [], [], []   # each item: dict(row=..., pid=...)


def add(lst, row, pid):
    lst.append({"row": row, "pid": pid})


cuota_n, pedido_n, insc_n = 5000, 10200, 1

for p in members:
    if p["kind"] == "member_old":
        joined = rand_date(date(2022, 1, 10), date(2023, 12, 15))
        p["belt_i"] = rnd.randint(1, 5)
    else:
        joined = rand_date(DATA_START, date(2026, 11, 20))
        p["belt_i"] = 0
        if rnd.random() < 0.7:  # most new members came through a free trial class first
            trial = joined - timedelta(days=rnd.randint(2, 25))
            add(eventos, dict(inscripcion_id=None, nombre_completo=full_name(p, rnd.random() < 0.3),
                              movil=p["phone"], localidad=p["city"], evento="Clase de prueba", tipo="clase_prueba",
                              cinturon="blanco", fecha=trial, precio="0",
                              acepta_whatsapp=rnd.choice("SSN")), p["pid"])
    p["joined"] = joined
    p["leaves"] = rand_date(joined + timedelta(days=100), LAST_DAY + timedelta(days=400)) if rnd.random() < 0.38 else None
    p["plan"] = rnd.choices(PLANS, weights=[6, 2, 3])[0]
    p["consent_email"] = "S" if rnd.random() < 0.72 else "N"
    # quarterly fees from max(joined, software start)
    start = max(joined, DATA_START)
    if start > joined:  # old members: align to their joining quarter
        start = date(2024, ((joined.month - 1) // 3) * 3 + 1, min(joined.day, 28))
    d = start
    while d <= LAST_DAY and (p["leaves"] is None or d < p["leaves"]):
        add(cuotas, dict(cuota_id=None, nombre=full_name(p), email=p["email"], telefono=p["phone"],
                         municipio=p["city"], plan=p["plan"][0], periodo_inicio=d, importe_eur=p["plan"][1],
                         acepta_comunicaciones=p["consent_email"], fecha_consentimiento=joined), p["pid"])
        m = d.month + 3
        d = date(d.year + (m - 1) // 12, (m - 1) % 12 + 1, min(d.day, 28))
    # shop
    if rnd.random() < 0.55:
        for _ in range(rnd.randint(1, 4)):
            prod = rnd.choice(PRODUCTS)
            add(tienda, dict(pedido_id=None, email_cliente=p["email"], nombre_envio=full_name(p, rnd.random() < 0.15),
                             ciudad_envio=p["city"], fecha=rand_date(max(joined, DATA_START), LAST_DAY),
                             producto=prod[0], categoria=prod[1], importe_eur=prod[2],
                             newsletter=rnd.choice(["true", "false"])), p["pid"])
    # seminars and championships
    if rnd.random() < 0.4:
        for _ in range(rnd.randint(1, 3)):
            ev = rnd.choice(EVENTS_PAID)
            p["belt_i"] = min(6, p["belt_i"] + rnd.choice([0, 0, 1]))
            add(eventos, dict(inscripcion_id=None, nombre_completo=full_name(p, rnd.random() < 0.3),
                              movil=p["phone"], localidad=p["city"], evento=ev[0], tipo=ev[1],
                              cinturon=BELTS[p["belt_i"]], fecha=rand_date(max(joined, DATA_START), LAST_DAY),
                              precio=ev[2], acepta_whatsapp=rnd.choice("SSN")), p["pid"])

for p in people:
    if p["kind"] == "prospect":
        trial = rand_date(DATA_START, LAST_DAY)
        add(eventos, dict(inscripcion_id=None, nombre_completo=full_name(p, rnd.random() < 0.3), movil=p["phone"],
                          localidad=p["city"], evento="Clase de prueba", tipo="clase_prueba", cinturon="blanco",
                          fecha=trial, precio="0", acepta_whatsapp=rnd.choice("SSN")), p["pid"])
        if rnd.random() < 0.3:
            prod = rnd.choice(PRODUCTS[:4])
            add(tienda, dict(pedido_id=None, email_cliente=p["email"], nombre_envio=full_name(p), ciudad_envio=p["city"],
                             fecha=rand_date(trial, min(LAST_DAY, trial + timedelta(days=60))), producto=prod[0],
                             categoria=prod[1], importe_eur=prod[2], newsletter=rnd.choice(["true", "false"])), p["pid"])
    elif p["kind"] == "shop_only":
        for _ in range(rnd.randint(1, 3)):
            prod = rnd.choice(PRODUCTS)
            add(tienda, dict(pedido_id=None, email_cliente=p["email"], nombre_envio=full_name(p), ciudad_envio=p["city"],
                             fecha=rand_date(DATA_START, LAST_DAY), producto=prod[0], categoria=prod[1],
                             importe_eur=prod[2], newsletter=rnd.choice(["true", "false", "false"])), p["pid"])
    elif p["kind"] == "external":
        p["belt_i"] = rnd.randint(2, 6)
        for _ in range(rnd.randint(1, 2)):
            ev = rnd.choice(EVENTS_PAID)
            add(eventos, dict(inscripcion_id=None, nombre_completo=full_name(p, rnd.random() < 0.3), movil=p["phone"],
                              localidad=p["city"], evento=ev[0], tipo=ev[1], cinturon=BELTS[p["belt_i"]],
                              fecha=rand_date(DATA_START, LAST_DAY), precio=ev[2],
                              acepta_whatsapp=rnd.choice("SSN")), p["pid"])
        if rnd.random() < 0.35:
            prod = rnd.choice(PRODUCTS)
            add(tienda, dict(pedido_id=None, email_cliente=p["email"], nombre_envio=full_name(p), ciudad_envio=p["city"],
                             fecha=rand_date(DATA_START, LAST_DAY), producto=prod[0], categoria=prod[1],
                             importe_eur=prod[2], newsletter="false"), p["pid"])

# chronological order inside each file, then assign the source's own ids
for lst, key in ((cuotas, "periodo_inicio"), (tienda, "fecha"), (eventos, "fecha")):
    lst.sort(key=lambda r: (r["row"][key], r["pid"]))
for r in cuotas:
    r["row"]["cuota_id"] = f"C-{cuota_n}"; cuota_n += 1
for r in tienda:
    r["row"]["pedido_id"] = f"WEB-{pedido_n}"; pedido_n += 1
for r in eventos:
    r["row"]["inscripcion_id"] = f"EV-{insc_n:04d}"; insc_n += 1

defects = {}
by_pid = {p["pid"]: p for p in people}

# D1 · 12 members changed email midway: same phone, two different emails in the fee file
cands = [p for p in members if sum(1 for r in cuotas if r["pid"] == p["pid"]) >= 3]
d1 = rnd.sample(cands, 12)
for p in d1:
    rows = [r for r in cuotas if r["pid"] == p["pid"]]
    alt = new_email(p["first"], p["l2"])
    for r in rows[len(rows) // 2:]:
        r["row"]["email"] = alt
    # later shop orders use the new address too
    for r in tienda:
        if r["pid"] == p["pid"] and r["row"]["fecha"] >= rows[len(rows) // 2]["row"]["periodo_inicio"]:
            r["row"]["email_cliente"] = alt
defects["D1"] = (12, "people who changed email midway: two different emails on the same phone (fee file)")

# D2 · 10 members buy online with their work email: no shared identifier with the fee file, same name + city
d1_ids = {p["pid"] for p in d1}
shop_members = [p for p in members if p["pid"] not in d1_ids and any(r["pid"] == p["pid"] for r in tienda)
                and any(r["pid"] == p["pid"] for r in cuotas)]
d2 = rnd.sample(shop_members, 10)
for p in d2:
    work = new_email(p["first"], p["l1"], WORK_DOMAINS)
    for r in tienda:
        if r["pid"] == p["pid"]:
            r["row"]["email_cliente"] = work
            r["row"]["nombre_envio"] = full_name(p)
defects["D2"] = (10, "members who buy online with a different (work) email: same full name + city, nothing else in common")

# D3 · 4 couples: both members, different emails, one phone shared (the family mobile)
d2_ids = {p["pid"] for p in d2}
pool = [p for p in members if p["pid"] not in d1_ids | d2_ids and any(r["pid"] == p["pid"] for r in cuotas)]
d3_pairs = []
while len(d3_pairs) < 4:
    a, b = rnd.sample(pool, 2)
    if a["first"] != b["first"] and a not in sum(d3_pairs, ()) and b not in sum(d3_pairs, ()):
        d3_pairs.append((a, b))
for a, b in d3_pairs:
    for r in cuotas:
        if r["pid"] == b["pid"]:
            r["row"]["telefono"] = a["phone"]
    for r in eventos:
        if r["pid"] == b["pid"]:
            r["row"]["movil"] = a["phone"]
defects["D3"] = (4, "couples who are two different people but give the same (family) phone, each with their own email")

# D4 · 25 rows with an empty email: 15 in the fee file (phone still there), 10 in the shop (name + city only)
cand_c = [r for r in cuotas if r["pid"] not in d1_ids]
for r in rnd.sample(cand_c, 15):
    r["row"]["email"] = ""
for r in rnd.sample(tienda, 10):
    r["row"]["email_cliente"] = ""
defects["D4"] = (25, "rows with an empty email (15 in cuotas.csv, 10 in tienda.csv)")

# D5 · 8 sign-up sheets where the phone was written in the name box and the phone box left empty
d5 = rnd.sample([r for r in eventos], 8)
for r in d5:
    ph = r["row"]["movil"]
    r["row"]["nombre_completo"] = f"{ph[:3]} {ph[3:5]} {ph[5:7]} {ph[7:]}"
    r["row"]["movil"] = ""
defects["D5"] = (8, "rows in eventos.csv with the phone typed into the name field and the phone field empty")

# D6 · malformed values the normaliser must reject (not repair)
for r in rnd.sample([r for r in cuotas if r["row"]["email"]], 4):
    r["row"]["email"] = r["row"]["email"].rsplit(".", 1)[0]        # 'ana.gil@correo'  (no TLD)
for r in rnd.sample([r for r in eventos if r["row"]["movil"]], 3):
    r["row"]["movil"] = r["row"]["movil"][:8]                       # 8 digits
defects["D6"] = (7, "malformed identifiers: 4 emails without a domain ending (cuotas.csv), 3 phones with 8 digits (eventos.csv)")

# D7 · inconsistent writing (case, accents, spaces, phone formats) — counted per row touched
touched = 0


def mess_name(n):
    k = rnd.random()
    if k < 0.35: return ascii_lower(n).upper()          # MARIA LOPEZ
    if k < 0.6: return n.upper()                        # MARÍA LÓPEZ
    if k < 0.8: return "  " + n.replace(" ", "  ") + " "
    return ascii_lower(n)


def mess_phone(ph):
    return rnd.choice([f"{ph[:3]} {ph[3:5]} {ph[5:7]} {ph[7:]}", f"+34 {ph}", f"0034{ph}", f"{ph[:3]}-{ph[3:6]}-{ph[6:]}",
                       f"(+34) {ph[:3]} {ph[3:]}"])


for lst, nk, ek, pk in ((cuotas, "nombre", "email", "telefono"), (tienda, "nombre_envio", "email_cliente", None),
                        (eventos, "nombre_completo", None, "movil")):
    for r in lst:
        if rnd.random() < 0.3:
            touched += 1
            row = r["row"]
            if not any(ch.isdigit() for ch in row[nk]):
                row[nk] = mess_name(row[nk])
            if ek and row[ek] and rnd.random() < 0.6:
                row[ek] = (row[ek].upper() if rnd.random() < 0.5 else row[ek].capitalize()) + rnd.choice(["", " ", "  "])
            if pk and row[pk] and len(row[pk]) == 9 and rnd.random() < 0.7:
                row[pk] = mess_phone(row[pk])
defects["D7"] = (touched, "rows written inconsistently: case, missing accents, extra spaces, mixed-case emails with trailing spaces, phone formats (+34, 0034, dashes, brackets)")

# D8 · consent withdrawn later: 3 members said yes when joining and no on a later renewal form
d8 = rnd.sample([p for p in members if p["consent_email"] == "S"
                 and sum(1 for r in cuotas if r["pid"] == p["pid"]) >= 3], 3)
for p in d8:
    rows = [r for r in cuotas if r["pid"] == p["pid"]]
    last_date = rows[-2]["row"]["periodo_inicio"]
    for r in rows[-2:]:
        r["row"]["acepta_comunicaciones"] = "N"
        r["row"]["fecha_consentimiento"] = last_date
defects["D8"] = (3, "members who withdrew email consent on a later renewal (latest answer must win)")


# serialise dates: ISO in the fee file, dd/mm/yyyy in the other two
def fmt(lst, key, iso):
    for r in lst:
        for k in (key, "fecha_consentimiento"):
            if k in r["row"] and isinstance(r["row"][k], date):
                d = r["row"][k]
                r["row"][k] = d.isoformat() if iso else d.strftime("%d/%m/%Y")


fmt(cuotas, "periodo_inicio", True)
fmt(tienda, "fecha", False)
fmt(eventos, "fecha", False)
defects["D9"] = ("all", "dates in yyyy-mm-dd in cuotas.csv and dd/mm/yyyy in tienda.csv and eventos.csv")

# D10 · 15 exact duplicate rows, 5 per file, inserted right after the original (double click on "save")
dups = 0
for lst in (cuotas, tienda, eventos):
    for r in rnd.sample(lst, 5):
        lst.insert(lst.index(r) + 1, {"row": dict(r["row"]), "pid": r["pid"], "dup": True})
        dups += 1
defects["D10"] = (dups, "exact duplicate rows, 5 per file (same id, same content)")

# ---------------------------------------------------------------- write files
cols = {
    "cuotas": ["cuota_id", "nombre", "email", "telefono", "municipio", "plan", "periodo_inicio", "importe_eur",
               "acepta_comunicaciones", "fecha_consentimiento"],
    "tienda": ["pedido_id", "email_cliente", "nombre_envio", "ciudad_envio", "fecha", "producto", "categoria",
               "importe_eur", "newsletter"],
    "eventos": ["inscripcion_id", "nombre_completo", "movil", "localidad", "evento", "tipo", "cinturon", "fecha",
                "precio", "acepta_whatsapp"],
}
truth = []
for name, lst in (("cuotas", cuotas), ("tienda", tienda), ("eventos", eventos)):
    with open(OUT / f"{name}.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=cols[name])
        w.writeheader()
        for i, r in enumerate(lst, start=1):
            w.writerow({c: r["row"][c] for c in cols[name]})
            truth.append((name, i, r["row"][cols[name][0]], r["pid"]))

with open(OUT / "truth_rows.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["source_name", "file_row", "source_id", "true_person"])
    w.writerows(truth)

# ---------------------------------------------------------------- ground-truth summary
from collections import defaultdict
sources_of = defaultdict(set)
for s, _, _, pid in truth:
    sources_of[pid].add(s)
multi = sum(1 for v in sources_of.values() if len(v) > 1)
three = sum(1 for v in sources_of.values() if len(v) == 3)

lines = ["# Defects injected (ground truth)", "",
         f"Generated by `scripts/generate_data.py` with seed `{SEED}`. Data cut-off date: {AS_OF.isoformat()}.", "",
         "## Row counts", "",
         "| File | Rows |", "|---|---|",
         f"| cuotas.csv | {len(cuotas)} |", f"| tienda.csv | {len(tienda)} |", f"| eventos.csv | {len(eventos)} |",
         f"| **total** | **{len(cuotas) + len(tienda) + len(eventos)}** |", "",
         "## The real people behind the rows", "",
         f"- Invented people: **{len(people)}**, of whom **{len(sources_of)}** appear in at least one file ({len(members)} members, "
         f"{sum(p['kind'] == 'prospect' for p in people)} trial-class prospects, "
         f"{sum(p['kind'] == 'shop_only' for p in people)} online-shop-only buyers, "
         f"{sum(p['kind'] == 'external' for p in people)} judokas from other clubs who come to seminars/championships; one early member left before the 2024 software change and has no rows)",
         f"- People who appear in more than one file: **{multi}** (in all three: {three})", "",
         "## Defects", "", "| Id | Count | Defect |", "|---|---|---|"]
for k, (n, desc) in defects.items():
    lines.append(f"| {k} | {n} | {desc} |")
lines += ["", "## What a correct resolution should do with them", "",
          "- D1 → merged automatically (pass 3: same phone, different email, compatible name), flagged.",
          "- D2 → **not** merged automatically: only name + city in common. Must appear in the review queue (pass 4).",
          "- D3 → **not** merged: same phone but different first names. Must appear in the review queue.",
          "- D4 → fee rows recovered through the phone (pass 2); shop rows can only be suggested by name + city.",
          "- D5, D6 → the normaliser returns null; those rows cannot be matched automatically and are counted, not guessed.",
          "- D8 → the latest consent answer wins: those 3 people must not be in any email audience.",
          "- D10 → linked to the same contact as the original, no second interaction created.", ""]
(OUT / "defects_injected.md").write_text("\n".join(lines), encoding="utf-8")
print("\n".join(lines[:22]))
