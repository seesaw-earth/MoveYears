# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Scoring and decision rules, exactly as published (numbers from standards.json).

Mirrors MoveWell/Assessment/Scoring.swift; tests/test_scoring.py and the parity fixtures keep the two equal.
Values that come from a video estimate never reach these functions in the public build: the app passes only
values measured the standard way (a helper's timer, a count, a confirmed 10 s hold).
"""
from __future__ import annotations
from typing import Optional
from .standards import STANDARDS, hits, cutoff, compare

S = STANDARDS


# ---------------------------------------------------------------- SPPB

def _table_points(rows, value: float) -> int:
    """First row whose comparison holds ('any' always holds); 0 when none does."""
    for row in rows:
        if row['op'] == 'any' or compare(value, row['op'], row['value']):
            return row['points']
    return 0


def sppb_balance_points(side_by_side_s: Optional[float], semi_tandem_s: Optional[float],
                        tandem_s: Optional[float]) -> int:
    """0–4. A position not held for 10 s ends the balance test (the later ones count 0)."""
    if side_by_side_s is None or side_by_side_s < 10.0:
        return 0
    if semi_tandem_s is None or semi_tandem_s < 10.0:
        return 1
    pts = 2
    if tandem_s is not None:
        for row in S['sppb']['tandem_points']:
            if tandem_s >= row['min_s']:
                pts += row['points']
                break
    return pts


def sppb_gait_points(time_4m_s: Optional[float]) -> int:
    """0 if unable (None), else 1–4 by the faster of two 4 m walks."""
    if time_4m_s is None or time_4m_s <= 0:
        return 0
    return _table_points(S['sppb']['gait4m_points'], time_4m_s)


def sppb_chair_points(time_5_s: Optional[float]) -> int:
    """0 if unable, arms needed (None) or > 60 s; else 1–4."""
    if time_5_s is None or time_5_s <= 0:
        return 0
    return _table_points(S['sppb']['chair5_points'], time_5_s)


def sppb(side_by_side_s, semi_tandem_s, tandem_s, gait_4m_s, chair5_s) -> dict:
    b = sppb_balance_points(side_by_side_s, semi_tandem_s, tandem_s)
    g = sppb_gait_points(gait_4m_s)
    c = sppb_chair_points(chair5_s)
    total = b + g + c
    category = next(r['label'] for r in S['sppb']['categories_wst888'] if total >= r['min'])
    return {'balance': b, 'gait': g, 'chair': c, 'total': total, 'category_wst888': category,
            'low_ewgsop2': hits('sppb.ewgsop2', total), 'low_awgs': hits('sppb.awgs', total)}


# ---------------------------------------------------------------- questionnaires

def frail(fatigue: bool, resistance: bool, ambulation: bool, illnesses: int, weight_loss: bool) -> dict:
    """FRAIL: illnesses counts the 11 listed conditions; 5 or more scores 1."""
    pts = int(fatigue) + int(resistance) + int(ambulation) + int(illnesses >= 5) + int(weight_loss)
    if hits('frail.frail', pts):
        cat = 'frail'
    elif hits('frail.prefrail', pts):
        cat = 'prefrail'
    else:
        cat = 'robust'
    return {'points': pts, 'category': cat}


def sarcf(strength: int, walking: int, chair: int, stairs: int, falls: int,
          calf_cm: Optional[float] = None, sex: Optional[str] = None) -> dict:
    """Items 0–2 each. SARC-CalF adds 10 points when the calf circumference is under the AWGS cut-off."""
    for v in (strength, walking, chair, stairs, falls):
        if v not in (0, 1, 2):
            raise ValueError('SARC-F items are 0, 1 or 2')
    pts = strength + walking + chair + stairs + falls
    out = {'points': pts, 'positive': hits('sarcf', pts)}
    if calf_cm is not None and sex in ('male', 'female'):
        low = hits(f'calf.awgs.{sex}', calf_cm)
        calf_pts = pts + (10 if low else 0)
        out.update({'calf_low': low, 'sarccalf_points': calf_pts, 'sarccalf_positive': hits('sarccalf', calf_pts)})
    return out


def sarcf_falls_item(falls_past_year: int) -> int:
    """SARC-F falls item: none 0, 1–3 falls 1, 4 or more 2."""
    if falls_past_year <= 0:
        return 0
    return 1 if falls_past_year <= 3 else 2


# ---------------------------------------------------------------- falls (WFG 2022 = WS/T 887—2026)

KEY = ('fell', 'unsteady', 'worried')
SEVERITY = ('injury', 'two_or_more', 'could_not_get_up', 'syncope')


def fall_risk(answers: dict, frail_points: Optional[int] = None,
              gait_speed_mps: Optional[float] = None, tug_s: Optional[float] = None) -> dict:
    """Risk level 'low' | 'intermediate' | 'high', or 'incomplete' with what is still needed.

    answers: booleans for KEY and, when any key answer is yes, SEVERITY (falls questions are False when the
    person has not fallen). Frailty comes from the FRAIL scale (>= 3). Mobility values must be standard timed
    measurements (helper's timer), never video estimates.
    """
    reasons: list[str] = []
    missing = [k for k in KEY if answers.get(k) is None]
    if missing:
        return {'level': 'incomplete', 'step': 1, 'missing': missing, 'reasons': reasons}
    if not any(answers[k] for k in KEY):
        return {'level': 'low', 'step': 1, 'missing': [], 'reasons': ['no_key_findings']}
    reasons += [k for k in KEY if answers[k]]
    missing = [k for k in SEVERITY if answers.get(k) is None]
    if frail_points is None:
        missing.append('frail')
    severe = [k for k in SEVERITY if answers.get(k)]
    if frail_points is not None and hits('frail.frail', frail_points):
        severe.append('frail')
    if severe:
        return {'level': 'high', 'step': 2, 'missing': [], 'reasons': reasons + severe}
    if missing:
        return {'level': 'incomplete', 'step': 2, 'missing': missing, 'reasons': reasons}
    impaired = []
    if gait_speed_mps is not None and hits('gait.wfg', gait_speed_mps):
        impaired.append('gait.wfg')
    if tug_s is not None and hits('tug.wfg', tug_s):
        impaired.append('tug.wfg')
    if gait_speed_mps is None and tug_s is None:
        return {'level': 'incomplete', 'step': 3, 'missing': ['gait_or_tug'], 'reasons': reasons}
    if impaired:
        return {'level': 'intermediate', 'step': 3, 'missing': [], 'reasons': reasons + impaired}
    return {'level': 'low', 'step': 3, 'missing': [], 'reasons': reasons + ['mobility_ok']}


# ---------------------------------------------------------------- sarcopenia case finding

def sarcopenia(framework: str, sex: Optional[str], sarcf_points: Optional[int] = None,
               calf_cm: Optional[float] = None, grip_kg: Optional[float] = None,
               chair5_s: Optional[float] = None, gait_speed_mps: Optional[float] = None,
               sppb_points: Optional[int] = None, tug_s: Optional[float] = None,
               age: Optional[float] = None, finger_ring: Optional[str] = None) -> dict:
    """framework 'AWGS' (AWGS 2019 community pathway), 'AWGS2025' or 'EWGSOP2' (Find–Assess). Never a diagnosis:
    the strongest outcome is 'possible' (AWGS) or 'probable' (EWGSOP2) sarcopenia, to be confirmed by a clinician
    with a muscle-mass measurement.

    AWGS 2025 (needs the age): possible sarcopenia is low grip strength alone, with age-specific thresholds (50-64,
    65 and over); a positive case-finding screen (SARC-F, calf circumference, SARC-CalF, or a finger-ring test
    'smaller') without low grip is 'at_risk' (grip not measured) or 'at_risk_strength_ok'. Gait speed, five chair
    stands and the SPPB are outcomes: listed in 'severity' (kept as the field's name) but never change the status.
    Under 50 the framework does not apply ('not_applicable_age')."""
    out = {'framework': framework, 'findings': [], 'severity': []}
    if framework == 'AWGS2025':
        if age is None:
            out['status'] = 'incomplete'
            return out
        if age < 50:
            out['status'] = 'not_applicable_age'
            return out
        mid = '.mid' if age < 65 else ''
        find = []
        if sarcf_points is not None and hits('sarcf', sarcf_points):
            find.append('sarcf')
        if calf_cm is not None and sex in ('male', 'female') and hits(f'calf.awgs.{sex}', calf_cm):
            find.append('calf')
        if sarcf_points is not None and calf_cm is not None and sex in ('male', 'female'):
            calf_pts = sarcf_points + (10 if hits(f'calf.awgs.{sex}', calf_cm) else 0)
            if hits('sarccalf', calf_pts):
                find.append('sarccalf')
        if finger_ring == 'smaller':
            find.append('finger_ring')
        low = grip_kg is not None and sex in ('male', 'female') and hits(f'grip.awgs2025{mid}.{sex}', grip_kg)
        out['findings'] = find + ([f'grip.awgs2025{mid}'] if low else [])
        screened = sarcf_points is not None or calf_cm is not None or finger_ring is not None
        if low:
            out['status'] = 'possible'
        elif find:
            out['status'] = 'at_risk' if grip_kg is None else 'at_risk_strength_ok'
        elif not screened and grip_kg is None:
            out['status'] = 'incomplete'
        else:
            out['status'] = 'not_indicated'
        outcomes = [(f'gait.awgs2025{mid}', gait_speed_mps), (f'chair5.awgs2025{mid}', chair5_s)]
        if not mid:
            outcomes.append(('sppb.awgs2025', sppb_points))
        for cid, v in outcomes:
            if v is not None and hits(cid, v):
                out['severity'].append(cid)
        return out
    if framework == 'AWGS':
        find = []
        if sarcf_points is not None and hits('sarcf', sarcf_points):
            find.append('sarcf')
        if calf_cm is not None and sex in ('male', 'female') and hits(f'calf.awgs.{sex}', calf_cm):
            find.append('calf')
        if sarcf_points is not None and calf_cm is not None and sex in ('male', 'female'):
            calf_pts = sarcf_points + (10 if hits(f'calf.awgs.{sex}', calf_cm) else 0)
            if hits('sarccalf', calf_pts):
                find.append('sarccalf')
        if sarcf_points is None and calf_cm is None:
            out['status'] = 'incomplete'
            return out
        out['findings'] = find
        if not find:
            out['status'] = 'not_indicated'
            return out
        low = []
        if grip_kg is not None and sex in ('male', 'female') and hits(f'grip.awgs.{sex}', grip_kg):
            low.append('grip.awgs')
        if chair5_s is not None and hits('chair5.awgs', chair5_s):
            low.append('chair5.awgs')
        out['findings'] += low
        if low:
            out['status'] = 'possible'
        elif grip_kg is None and chair5_s is None:
            out['status'] = 'needs_strength'
        else:
            out['status'] = 'screen_positive_strength_ok'
        if gait_speed_mps is not None and hits('gait.awgs', gait_speed_mps):
            out['severity'].append('gait.awgs')
        if sppb_points is not None and hits('sppb.awgs', sppb_points):
            out['severity'].append('sppb.awgs')
        return out
    if framework == 'EWGSOP2':
        if sarcf_points is None:
            out['status'] = 'incomplete'
            return out
        if not hits('sarcf', sarcf_points):
            out['status'] = 'not_indicated'
            return out
        out['findings'].append('sarcf')
        low = []
        if grip_kg is not None and sex in ('male', 'female') and hits(f'grip.ewgsop2.{sex}', grip_kg):
            low.append('grip.ewgsop2')
        if chair5_s is not None and hits('chair5.ewgsop2', chair5_s):
            low.append('chair5.ewgsop2')
        out['findings'] += low
        if low:
            out['status'] = 'probable'
        elif grip_kg is None and chair5_s is None:
            out['status'] = 'needs_strength'
        else:
            out['status'] = 'screen_positive_strength_ok'
        for cid, v in (('gait.ewgsop2', gait_speed_mps), ('sppb.ewgsop2', sppb_points), ('tug.ewgsop2', tug_s)):
            if v is not None and hits(cid, v):
                out['severity'].append(cid)
        return out
    raise ValueError(framework)


def icope_locomotion(chair5_s: Optional[float]) -> dict:
    """WHO ICOPE step 1: five chair rises without the arms within 14 s? None = could not do it."""
    positive = chair5_s is None or hits('chair5.icope', chair5_s)
    return {'positive': positive}


# ---------------------------------------------------------------- reference values

def _row(rows, age):
    for r in rows:
        if r['age_min'] <= age <= r['age_max']:
            return r
    return None


def tug_reference(age: float) -> Optional[dict]:
    return _row(S['norms']['tug_mean_s']['rows'], int(age))


def gait_reference(age: float, sex: str) -> Optional[float]:
    r = _row(S['norms']['gait_speed_mean_mps']['rows'], int(age))
    return None if r is None or sex not in ('male', 'female') else r[sex]


def chair30_below_average(age: float, sex: str, count: int) -> Optional[bool]:
    r = _row(S['norms']['chair30_below_average']['rows'], int(age))
    if r is None or sex not in ('male', 'female'):
        return None
    return count < r[sex]


# ---------------------------------------------------------------- Senior Fitness Test norms

PERCENTILES = ('p10', 'p25', 'p50', 'p75', 'p90')


def fitness_sets(measure: str) -> list[str]:
    """Norm sets available for a measure, sorted by name."""
    m = S.get('fitness_norms', {}).get('measures', {}).get(measure)
    return sorted(m['sets']) if m else []


def preferred_fitness_set(measure: str, region: str) -> Optional[str]:
    """The region's preferred set, or None when that set does not cover the measure."""
    want = S.get('fitness_norms', {}).get('preferred', {}).get(region)
    return want if want in fitness_sets(measure) else None


def fitness_band(measure: str, set_name: str, age: float, sex: Optional[str], value: float) -> Optional[dict]:
    """Where a score lies in its age-and-sex group: band 'below' (< 25th percentile), 'within' (25th-75th, the
    published 'normal range', both ends included) or 'above' (> 75th); 'position' narrows it to the percentile
    interval when the set has 10th-90th percentiles. None outside the table's ages or without a sex."""
    m = S.get('fitness_norms', {}).get('measures', {}).get(measure)
    if m is None or set_name not in m['sets'] or sex not in ('male', 'female'):
        return None
    ns = m['sets'][set_name]
    row = _row(ns['rows'], int(age))
    if row is None:
        return None
    pct = row[sex]
    p25, p75 = pct['p25'], pct['p75']
    band = 'below' if value < p25 else ('above' if value > p75 else 'within')
    position = None
    if all(k in pct for k in PERCENTILES):
        position = '>p90'
        for k in PERCENTILES:
            if value < pct[k]:
                position = '<' + k
                break
    return {'set': set_name, 'source': ns['source'], 'band': band, 'p25': p25, 'p75': p75, 'position': position}


# ---------------------------------------------------------------- sit-to-stand muscle power (Alcazar)

G = 9.81


def sts_power(body_mass_kg: Optional[float], height_m: Optional[float], chair_height_m: Optional[float],
              rep_duration_s: Optional[float]) -> Optional[dict]:
    """Mean sit-to-stand power: force 0.9 x body mass x g over the rise from chair height to half the body height,
    covered in half of each repetition (Alcazar 2018, 2020). None when an input is missing or the chair is at or
    above half the body height."""
    if None in (body_mass_kg, height_m, chair_height_m, rep_duration_s):
        return None
    if body_mass_kg <= 0 or height_m <= 0 or chair_height_m <= 0 or rep_duration_s <= 0:
        return None
    rise = height_m * 0.5 - chair_height_m
    if rise <= 0:
        return None
    force = 0.9 * body_mass_kg * G
    velocity = rise / (rep_duration_s * 0.5)
    power = force * velocity
    return {'force_n': force, 'velocity_mps': velocity, 'absolute_w': power, 'relative_wkg': power / body_mass_kg}


def sts5_power(time5_s: Optional[float], body_mass_kg: Optional[float], height_m: Optional[float],
               chair_height_m: Optional[float]) -> Optional[dict]:
    """From the five-repetition chair stand time (Alcazar 2018): each repetition lasts time / 5."""
    if time5_s is None or time5_s <= 0:
        return None
    return sts_power(body_mass_kg, height_m, chair_height_m, time5_s / 5)


def sts30_power(count: Optional[int], body_mass_kg: Optional[float], height_m: Optional[float],
                chair_height_m: Optional[float]) -> Optional[dict]:
    """From the 30-s chair stand count (Alcazar 2020): each repetition lasts 30 / count."""
    if count is None or count < 1:
        return None
    return sts_power(body_mass_kg, height_m, chair_height_m, 30.0 / count)


def applies(c: dict, age: Optional[float]) -> bool:
    """An age-limited cut-off (AWGS 2025's 50-64 and 65+ thresholds) applies at that age; without an age, all do."""
    if age is None:
        return True
    return c.get('age_min', -1) <= age and (c.get('age_max') is None or age < c['age_max'] + 1)


def cutoffs_hit(measure: str, value: float, sex: Optional[str] = None, age: Optional[float] = None) -> list[str]:
    out = []
    for c in S['cutoffs']:
        if c['measure'] != measure:
            continue
        if 'sex' in c and c['sex'] != sex:
            continue
        if not applies(c, age):
            continue
        if hits(c['id'], value):
            out.append(c['id'])
    return out


# ---------------------------------------------------------------- change between two sessions

LOWER_IS_BETTER = {'tug_s', 'chair5_s'}


def change(measure: str, before: float, after: float, sex: Optional[str] = None) -> Optional[dict]:
    """None when no published threshold exists for the measure (or, for sex-specific MCIDs, without a sex)."""
    ch = S['change'].get(measure)
    if ch is None:
        return None
    delta = after - before
    better = (delta < 0) if measure in LOWER_IS_BETTER else (delta > 0)
    size = abs(delta)
    eps = 1e-9
    if ch['kind'] == 'mcid_by_sex':
        if sex not in ('male', 'female'):
            return None
        magnitude = 'small' if size + eps >= ch['mcid_' + sex] else 'within_error'
    elif 'mdc' in ch and ch['kind'] != 'meaningful':
        magnitude = 'beyond_mdc' if size + eps >= ch['mdc'] else 'within_error'
    else:
        if size + eps >= ch['substantial']:
            magnitude = 'substantial'
        elif size + eps >= ch['small']:
            magnitude = 'small'
        else:
            magnitude = 'within_error'
    direction = 'none' if magnitude == 'within_error' else ('better' if better else 'worse')
    return {'delta': delta, 'magnitude': magnitude, 'direction': direction}
