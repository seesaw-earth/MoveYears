# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Scoring rules against the published tables (worked examples, boundaries)."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from elder import standards, scoring as sc

failures = []


def check(name, got, want):
    if got != want:
        failures.append(f'{name}: got {got!r}, want {want!r}')


check('standards valid', standards.validate(), [])

# SPPB balance: a failed position ends the test.
check('bal none', sc.sppb_balance_points(None, None, None), 0)
check('bal sbs 9.9', sc.sppb_balance_points(9.9, 10, 10), 0)
check('bal semi fail', sc.sppb_balance_points(10, 7, None), 1)
check('bal tandem 2.9', sc.sppb_balance_points(10, 10, 2.9), 2)
check('bal tandem 3', sc.sppb_balance_points(10, 10, 3.0), 3)
check('bal tandem 9.99', sc.sppb_balance_points(10, 10, 9.99), 3)
check('bal tandem 10', sc.sppb_balance_points(10, 10, 10.0), 4)
# SPPB 4 m walk (NIA table).
for t, p in [(None, 0), (3.0, 4), (4.81, 4), (4.82, 3), (6.20, 3), (6.21, 2), (8.70, 2), (8.71, 1), (25.0, 1)]:
    check(f'gait {t}', sc.sppb_gait_points(t), p)
# SPPB chair stands.
for t, p in [(None, 0), (9.0, 4), (11.19, 4), (11.20, 3), (13.69, 3), (13.70, 2), (16.69, 2), (16.70, 1), (60.0, 1), (60.01, 0)]:
    check(f'chair {t}', sc.sppb_chair_points(t), p)
r = sc.sppb(10, 10, 10, 4.0, 10.0)
check('sppb 12', (r['total'], r['category_wst888'], r['low_awgs'], r['low_ewgsop2']), (12, 'good', False, False))
r = sc.sppb(10, 10, 5, 6.0, 12.0)
check('sppb 9', (r['total'], r['category_wst888'], r['low_awgs'], r['low_ewgsop2']), (9, 'moderate', True, False))
r = sc.sppb(10, 10, 2, 7.0, 15.0)
check('sppb 6', (r['total'], r['category_wst888'], r['low_awgs'], r['low_ewgsop2']), (6, 'poor', True, True))

# FRAIL.
check('frail 0', sc.frail(False, False, False, 2, False), {'points': 0, 'category': 'robust'})
check('frail illnesses 5', sc.frail(False, False, False, 5, False), {'points': 1, 'category': 'prefrail'})
check('frail 3', sc.frail(True, True, False, 0, True), {'points': 3, 'category': 'frail'})
# SARC-F and SARC-CalF.
check('sarcf 3', sc.sarcf(1, 1, 0, 1, 0)['positive'], False)
check('sarcf 4', sc.sarcf(1, 1, 1, 1, 0)['positive'], True)
r = sc.sarcf(0, 1, 0, 0, 0, calf_cm=32.5, sex='female')
check('sarccalf female low calf', (r['calf_low'], r['sarccalf_points'], r['sarccalf_positive']), (True, 11, True))
r = sc.sarcf(0, 1, 0, 0, 0, calf_cm=33.0, sex='female')
check('sarccalf female calf at cut', (r['calf_low'], r['sarccalf_positive']), (False, False))
check('sarcf falls', [sc.sarcf_falls_item(n) for n in (0, 1, 3, 4, 9)], [0, 1, 1, 2, 2])

# Falls: WFG 2022 / WS/T 887 stratification.
no = {'fell': False, 'unsteady': False, 'worried': False}
check('fall low no key', sc.fall_risk(no)['level'], 'low')
check('fall incomplete key', sc.fall_risk({'fell': True})['level'], 'incomplete')
key = {'fell': True, 'unsteady': False, 'worried': True}
sev_no = dict(key, injury=False, two_or_more=False, could_not_get_up=False, syncope=False)
check('fall needs frail', sc.fall_risk(sev_no)['missing'], ['frail'])
check('fall high injury', sc.fall_risk(dict(sev_no, injury=True), frail_points=0)['level'], 'high')
check('fall high frail', sc.fall_risk(sev_no, frail_points=3)['reasons'][-1], 'frail')
check('fall high even without mobility', sc.fall_risk(dict(sev_no, syncope=True), frail_points=None)['level'], 'high')
check('fall needs mobility', sc.fall_risk(sev_no, frail_points=2)['missing'], ['gait_or_tug'])
check('fall intermediate gait', sc.fall_risk(sev_no, frail_points=2, gait_speed_mps=0.79)['level'], 'intermediate')
check('fall low gait 0.8', sc.fall_risk(sev_no, frail_points=2, gait_speed_mps=0.80)['level'], 'low')
check('fall intermediate tug', sc.fall_risk(sev_no, frail_points=0, tug_s=15.1)['level'], 'intermediate')
check('fall low tug 15', sc.fall_risk(sev_no, frail_points=0, tug_s=15.0)['level'], 'low')
check('fall either impaired', sc.fall_risk(sev_no, frail_points=0, gait_speed_mps=1.1, tug_s=16)['level'], 'intermediate')

# Sarcopenia case finding.
r = sc.sarcopenia('AWGS', 'male', sarcf_points=4, chair5_s=12.0)
check('awgs possible chair', (r['status'], r['findings']), ('possible', ['sarcf', 'chair5.awgs']))
r = sc.sarcopenia('AWGS', 'female', sarcf_points=1, calf_cm=32.0, grip_kg=20.0, chair5_s=10.0)
check('awgs calf positive strength ok', (r['status'], r['findings']), ('screen_positive_strength_ok', ['calf', 'sarccalf']))
r = sc.sarcopenia('AWGS', 'female', sarcf_points=1, calf_cm=34.0)
check('awgs not indicated', r['status'], 'not_indicated')
r = sc.sarcopenia('AWGS', 'male', sarcf_points=5)
check('awgs needs strength', r['status'], 'needs_strength')
r = sc.sarcopenia('AWGS', 'male', sarcf_points=5, grip_kg=27.9, gait_speed_mps=0.95, sppb_points=9)
check('awgs grip + severity', (r['status'], r['severity']), ('possible', ['gait.awgs', 'sppb.awgs']))
r = sc.sarcopenia('EWGSOP2', 'male', sarcf_points=4, chair5_s=15.0)
check('ewgsop2 chair 15 not low', r['status'], 'screen_positive_strength_ok')
r = sc.sarcopenia('EWGSOP2', 'female', sarcf_points=6, grip_kg=15.9, tug_s=20.0, gait_speed_mps=0.8)
check('ewgsop2 probable + severity', (r['status'], r['severity']), ('probable', ['gait.ewgsop2', 'tug.ewgsop2']))
check('ewgsop2 incomplete', sc.sarcopenia('EWGSOP2', 'male')['status'], 'incomplete')

# ICOPE.
check('icope 14', sc.icope_locomotion(14.0)['positive'], False)
check('icope 14.01', sc.icope_locomotion(14.01)['positive'], True)
check('icope unable', sc.icope_locomotion(None)['positive'], True)

# Reference values.
check('tug ref 72', sc.tug_reference(72)['mean'], 9.2)
check('tug ref 59', sc.tug_reference(59), None)
check('gait ref 81 f', sc.gait_reference(81, 'female'), 0.94)
check('chair30 72 m 11', sc.chair30_below_average(72, 'male', 11), True)
check('chair30 72 m 12', sc.chair30_below_average(72, 'male', 12), False)
check('chair30 96', sc.chair30_below_average(96, 'female', 3), None)
check('tug cutoffs 12', sc.cutoffs_hit('tug_s', 12.0), ['tug.steadi'])
check('tug cutoffs 20', sc.cutoffs_hit('tug_s', 20.0), ['tug.steadi', 'tug.wfg', 'tug.ewgsop2'])
check('gait cutoffs 0.8', sc.cutoffs_hit('gait_speed_mps', 0.8), ['gait.ewgsop2', 'gait.awgs', 'gait.awgs2025', 'gait.awgs2025.mid'])
check('gait cutoffs 0.8 at 70', sc.cutoffs_hit('gait_speed_mps', 0.8, age=70), ['gait.ewgsop2', 'gait.awgs', 'gait.awgs2025'])
check('grip female 17', sc.cutoffs_hit('grip_kg', 17.0, 'female'), ['grip.awgs.female', 'grip.awgs2025.female', 'grip.awgs2025.mid.female'])

# Change thresholds.
check('tug within', sc.change('tug_s', 11.0, 9.0)['magnitude'], 'within_error')
check('tug better', sc.change('tug_s', 11.5, 9.2)['direction'], 'better')
check('gait small', sc.change('gait_speed_mps', 0.90, 0.95)['magnitude'], 'small')
check('gait substantial worse', sc.change('gait_speed_mps', 1.00, 0.90), {'delta': 0.90 - 1.00, 'magnitude': 'substantial', 'direction': 'worse'})
check('chair30 mdc', sc.change('chair30_count', 10, 12)['magnitude'], 'within_error')
check('chair30 beyond', sc.change('chair30_count', 10, 13)['direction'], 'better')
check('sppb small', sc.change('sppb_points', 9, 10)['magnitude'], 'substantial')

# Senior Fitness Test norms: the published normal range (25th-75th percentile) includes both ends.
check('armcurl US f72 11', sc.fitness_band('arm_curl_count', 'SFT_US', 72, 'female', 11)['band'], 'below')
check('armcurl US f72 12', sc.fitness_band('arm_curl_count', 'SFT_US', 72, 'female', 12)['band'], 'within')
check('armcurl US f72 17', sc.fitness_band('arm_curl_count', 'SFT_US', 72, 'female', 17)['band'], 'within')
check('armcurl US f72 18', sc.fitness_band('arm_curl_count', 'SFT_US', 72, 'female', 18)['band'], 'above')
check('armcurl US m90', sc.fitness_band('arm_curl_count', 'SFT_US', 90, 'male', 12),
      {'set': 'SFT_US', 'source': 'SFT_NORMS', 'band': 'within', 'p25': 10.0, 'p75': 14.0, 'position': None})
check('armcurl US 95', sc.fitness_band('arm_curl_count', 'SFT_US', 95, 'male', 12), None)
check('armcurl US 59', sc.fitness_band('arm_curl_count', 'SFT_US', 59, 'male', 12), None)
check('armcurl no sex', sc.fitness_band('arm_curl_count', 'SFT_US', 70, None, 12), None)
check('step US m85', sc.fitness_band('step2min_count', 'SFT_US', 87, 'male', 58)['band'], 'below')
check('step US f60 107', sc.fitness_band('step2min_count', 'SFT_US', 60, 'female', 107)['band'], 'within')
# Sit-and-reach: inches x 2.54 (men 60-64: -2.5 to +4.0 in).
check('reach US m60 low', sc.fitness_band('sit_reach_cm', 'SFT_US', 62, 'male', -6.35)['band'], 'within')
check('reach US m60 below', sc.fitness_band('sit_reach_cm', 'SFT_US', 62, 'male', -6.36)['band'], 'below')
check('reach US m60 high', sc.fitness_band('sit_reach_cm', 'SFT_US', 62, 'male', 10.17)['band'], 'above')
check('reach US f90 range', [sc.fitness_band('sit_reach_cm', 'SFT_US', 91, 'female', 0)[k] for k in ('p25', 'p75')], [-11.43, 2.54])
# Urban Chinese percentiles (Zhao 2021): position narrows the band.
check('step CN f80 48', sc.fitness_band('step2min_count', 'CN_URBAN', 82, 'female', 48)['position'], '<p10')
check('step CN f80 49', sc.fitness_band('step2min_count', 'CN_URBAN', 82, 'female', 49)['position'], '<p25')
check('step CN f80 93', [sc.fitness_band('step2min_count', 'CN_URBAN', 82, 'female', 93)[k] for k in ('band', 'position')], ['within', '<p90'])
check('step CN f80 105', sc.fitness_band('step2min_count', 'CN_URBAN', 82, 'female', 105)['position'], '>p90')
check('armcurl CN m98', sc.fitness_band('arm_curl_count', 'CN_URBAN', 98, 'male', 13)['band'], 'within')
check('armcurl CN 99', sc.fitness_band('arm_curl_count', 'CN_URBAN', 99, 'male', 13), None)
check('chair30 CN f70', sc.fitness_band('chair30_count', 'CN_URBAN', 70, 'female', 12)['band'], 'below')
check('scratch US f72 edge', sc.fitness_band('back_scratch_cm', 'SFT_US', 72, 'female', -10.16)['band'], 'within')
check('scratch US f72 below', sc.fitness_band('back_scratch_cm', 'SFT_US', 72, 'female', -10.17)['band'], 'below')
check('scratch US m62 above', sc.fitness_band('back_scratch_cm', 'SFT_US', 62, 'male', 0.5)['band'], 'above')
check('scratch CN m90', [sc.fitness_band('back_scratch_cm', 'CN_URBAN', 90, 'male', -20.0)[k] for k in ('band', 'position')], ['within', '<p75'])
check('scratch preferred', [sc.preferred_fitness_set('back_scratch_cm', r) for r in ('asia', 'international')], ['CN_URBAN', 'SFT_US'])
check('preferred asia', sc.preferred_fitness_set('arm_curl_count', 'asia'), 'CN_URBAN')
check('preferred intl', sc.preferred_fitness_set('arm_curl_count', 'international'), 'SFT_US')
check('preferred intl chair30', sc.preferred_fitness_set('chair30_count', 'international'), 'SFT_US')
check('chair30 US m72 11 below', sc.fitness_band('chair30_count', 'SFT_US', 72, 'male', 11)['band'], 'below')
check('chair30 US m72 12 within', sc.fitness_band('chair30_count', 'SFT_US', 72, 'male', 12)['band'], 'within')
check('chair30 US f92 12 above', sc.fitness_band('chair30_count', 'SFT_US', 92, 'female', 12)['band'], 'above')
# The SFT lower bounds are STEADI's below-average numbers.
import elder.standards as ST
for row, steadi in zip(ST.STANDARDS['fitness_norms']['measures']['chair30_count']['sets']['SFT_US']['rows'],
                       ST.STANDARDS['norms']['chair30_below_average']['rows']):
    check(f"chair30 SFT = STEADI {row['age_min']}", (row['male']['p25'], row['female']['p25']), (steadi['male'], steadi['female']))

# AWGS 2025: possible sarcopenia is low grip alone, by age group; screens give 'at risk'; performance is an outcome.
aw = lambda **k: sc.sarcopenia('AWGS2025', **k)
check('awgs25 no age', aw(sex='male', grip_kg=20)['status'], 'incomplete')
check('awgs25 age 45', aw(sex='male', grip_kg=20, age=45)['status'], 'not_applicable_age')
check('awgs25 m70 grip 27.9', aw(sex='male', grip_kg=27.9, age=70)['status'], 'possible')
check('awgs25 m70 grip 28', aw(sex='male', grip_kg=28.0, age=70)['status'], 'not_indicated')
check('awgs25 m60 grip 33.9', [aw(sex='male', grip_kg=33.9, age=60)[k] for k in ('status', 'findings')], ['possible', ['grip.awgs2025.mid']])
check('awgs25 m64.9 grip 33', aw(sex='male', grip_kg=33.0, age=64.9)['status'], 'possible')
check('awgs25 m65 grip 33', aw(sex='male', grip_kg=33.0, age=65)['status'], 'not_indicated')
check('awgs25 f55 grip 19.9', aw(sex='female', grip_kg=19.9, age=55)['status'], 'possible')
check('awgs25 slow chair alone', aw(sex='male', chair5_s=14.0, age=72)['status'], 'incomplete')
r = aw(sex='male', sarcf_points=5, chair5_s=14.0, gait_speed_mps=0.9, sppb_points=8, age=72)
check('awgs25 screen + slow, no grip', [r['status'], r['findings'], r['severity']],
      ['at_risk', ['sarcf'], ['gait.awgs2025', 'chair5.awgs2025', 'sppb.awgs2025']])
r = aw(sex='female', finger_ring='smaller', grip_kg=21.0, chair5_s=10.5, gait_speed_mps=1.1, sppb_points=9, age=58)
check('awgs25 ring + grip ok, mid outcomes', [r['status'], r['findings'], r['severity']],
      ['at_risk_strength_ok', ['finger_ring'], ['gait.awgs2025.mid', 'chair5.awgs2025.mid']])
check('awgs25 ring fits', aw(sex='female', finger_ring='fits', age=70)['status'], 'not_indicated')
check('awgs25 calf + sarccalf', aw(sex='male', sarcf_points=1, calf_cm=33.0, age=70)['findings'], ['calf', 'sarccalf'])
# Age-limited cut-offs: only the line for that age applies.
check('cutoffs grip m60', sc.cutoffs_hit('grip_kg', 27.0, 'male', age=60), ['grip.awgs.male', 'grip.awgs2025.mid.male'])
check('cutoffs grip m70', sc.cutoffs_hit('grip_kg', 26.9, 'male', age=70), ['grip.awgs.male', 'grip.ewgsop2.male', 'grip.awgs2025.male'])
check('cutoffs gait 70', 'gait.awgs2025.mid' in sc.cutoffs_hit('gait_speed_mps', 1.1, age=70), False)
check('preferred asia chair30', sc.preferred_fitness_set('chair30_count', 'asia'), 'CN_URBAN')

# SFT risk zones.
check('chair30 risk 7', 'chair30.sft_risk' in sc.cutoffs_hit('chair30_count', 7), True)
check('chair30 risk 8', 'chair30.sft_risk' in sc.cutoffs_hit('chair30_count', 8), False)
check('armcurl risk 10', sc.cutoffs_hit('arm_curl_count', 10), ['armcurl.sft_risk'])
check('armcurl risk 11', sc.cutoffs_hit('arm_curl_count', 11), [])

# Sit-to-stand power (Alcazar): worked by hand.
# 70 kg, 1.65 m, chair 0.43 m, five stands in 12 s: force 0.9 x 70 x 9.81 = 618.03 N; rise 0.825 - 0.43 = 0.395 m
# in 12 / 5 x 0.5 = 1.2 s -> 0.329167 m/s; power 203.43 W; 2.906 W/kg.
p5 = sc.sts5_power(12.0, 70.0, 1.65, 0.43)
check('sts5 force', round(p5['force_n'], 6), 618.03)
check('sts5 power', round(p5['absolute_w'], 4), 203.4349)
check('sts5 relative', round(p5['relative_wkg'], 4), 2.9062)
# 73 kg, 1.74 m, chair 0.45 m, 37 stands in 30 s: 644.517 N x (0.42 / (30/37 x 0.5)) = 667.72 W.
p30 = sc.sts30_power(37, 73.0, 1.74, 0.45)
check('sts30 power', round(p30['absolute_w'], 3), 667.72)
check('sts30 relative', round(p30['relative_wkg'], 4), 9.1468)
check('sts 5 vs 30 same rep', abs(sc.sts5_power(6.0, 60, 1.6, 0.43)['absolute_w'] - sc.sts30_power(25, 60, 1.6, 0.43)['absolute_w']) < 1e-9, True)
check('sts chair too high', sc.sts5_power(12.0, 70.0, 0.86, 0.43), None)
check('sts missing mass', sc.sts5_power(12.0, None, 1.65, 0.43), None)
check('sts30 zero', sc.sts30_power(0, 70.0, 1.65, 0.43), None)
check('sts5 cut male 2.5', sc.cutoffs_hit('sts5_rel_power_wkg', 2.5, 'male'), ['sts5power.male'])
check('sts5 cut male 2.51', sc.cutoffs_hit('sts5_rel_power_wkg', 2.51, 'male'), [])
check('sts5 cut female 1.9', sc.cutoffs_hit('sts5_rel_power_wkg', 1.9, 'female'), ['sts5power.female'])
check('sts30 cut male 2.6', sc.cutoffs_hit('sts30_rel_power_wkg', 2.6, 'male'), [])
check('sts30 cut male 2.59', sc.cutoffs_hit('sts30_rel_power_wkg', 2.59, 'male'), ['sts30power.male'])
check('sts30 cut female 2.09', sc.cutoffs_hit('sts30_rel_power_wkg', 2.09, 'female'), ['sts30power.female'])

# Sex-specific MCID (Alcazar 2021) and measures without a published threshold.
check('sts30 mcid f 0.33', sc.change('sts30_rel_power_wkg', 2.00, 2.33, 'female')['magnitude'], 'small')
check('sts30 mcid f 0.32', sc.change('sts30_rel_power_wkg', 2.00, 2.32, 'female')['magnitude'], 'within_error')
check('sts30 mcid m 0.41', sc.change('sts30_rel_power_wkg', 3.00, 2.59, 'male')['magnitude'], 'within_error')
check('sts30 mcid m 0.42 worse', sc.change('sts30_rel_power_wkg', 3.00, 2.58, 'male')['direction'], 'worse')
check('sts30 mcid no sex', sc.change('sts30_rel_power_wkg', 2.0, 2.5), None)
check('no rule', sc.change('arm_curl_count', 10, 15), None)

if failures:
    print('\n'.join(failures))
    print(f'FAIL: {len(failures)}')
    sys.exit(1)
print('PASS: scoring (SPPB tables, FRAIL, SARC-F/SARC-CalF, WFG/WS/T 887 falls, AWGS/EWGSOP2, ICOPE, references, SFT norms and risk zones, STS power, change)')
