#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Add Spanish (es) names, descriptions and cues to motions.json. Usage: add_spanish_motions.py <in> <out>."""
import json
import sys

ES = {
    'deskbreak_neck_rotation': 'Rotación del cuello',
    'deskbreak_neck_nod': 'Flexión y extensión del cuello',
    'deskbreak_front_raise': 'Elevación frontal',
    'deskbreak_lateral_raise': 'Elevación lateral',
    'deskbreak_biceps_curl': 'Flexión de codos',
    'deskbreak_chair_neck_turn': 'Rotación del cuello en silla',
    'deskbreak_chair_neck_nod': 'Asentir con la cabeza en silla',
    'deskbreak_chair_front_raise': 'Elevación frontal en silla',
    'deskbreak_chair_lateral_raise': 'Elevación lateral en silla',
    'deskbreak_chair_biceps_curl': 'Flexión de codos en silla',
    'deskbreak_chair_neck_tilt': 'Inclinación lateral del cuello en silla',
    'deskbreak_chair_chin_tuck': 'Retracción del mentón en silla',
    'deskbreak_chair_shoulder_shrugs': 'Encogimiento de hombros en silla',
    'deskbreak_chair_shoulder_rolls': 'Círculos de hombros en silla',
    'deskbreak_chair_scapular_squeeze': 'Retracción escapular en silla',
    'deskbreak_chair_w_squeeze': 'Ejercicio escapular en W en silla',
    'deskbreak_chair_arm_circles': 'Círculos de brazos en silla',
    'deskbreak_chair_hands_to_shoulders': 'Manos a los hombros en silla',
    'deskbreak_chair_breathing_arms': 'Respiración con los brazos en silla',
    'deskbreak_chair_overhead_reach': 'Alcance alterno hacia arriba en silla',
    'deskbreak_chair_shoulder_press': 'Press de hombros en silla',
    'deskbreak_chair_rowing': 'Remo en silla',
    'deskbreak_chair_cat_cow': 'Gato-vaca en silla',
    'deskbreak_chair_hip_hinge': 'Bisagra de cadera en silla',
    'deskbreak_chair_back_extension': 'Extensión de espalda en silla',
    'deskbreak_chair_torso_circles': 'Círculos de tronco en silla',
    'deskbreak_chair_side_bend': 'Inclinación lateral en silla',
    'deskbreak_chair_twist': 'Rotación del tronco en silla',
    'deskbreak_chair_reach_across': 'Alcance cruzado en silla',
    'deskbreak_chair_punches': 'Golpes al frente en silla',
    'deskbreak_chair_overhead_punches': 'Golpes hacia arriba en silla',
    'deskbreak_chair_reach_up_stretch': 'Estiramiento hacia arriba en silla',
    'deskbreak_chair_upper_back_stretch': 'Estiramiento de la parte alta de la espalda en silla',
    'deskbreak_neck_side_tilt': 'Inclinación lateral del cuello',
    'deskbreak_chin_tuck': 'Retracción del mentón',
    'deskbreak_neck_half_circle': 'Medios círculos con el cuello',
    'deskbreak_levator_stretch': 'Estiramiento del elevador de la escápula',
    'deskbreak_shoulder_shrugs': 'Encogimiento de hombros',
    'deskbreak_shoulder_rolls_back': 'Círculos de hombros hacia atrás',
    'deskbreak_shoulder_rolls_forward': 'Círculos de hombros hacia delante',
    'deskbreak_scapular_squeeze': 'Retracción escapular',
    'deskbreak_arm_circles_small': 'Círculos pequeños de brazos',
    'deskbreak_y_raise': 'Elevación en Y',
    'deskbreak_t_raise': 'Elevación en T',
    'deskbreak_w_squeeze': 'Ejercicio escapular en W',
    'deskbreak_goalpost_rotation': 'Rotación de hombros con los brazos en portería',
    'deskbreak_standing_snow_angel': 'Ángel de nieve de pie',
    'deskbreak_external_rotation': 'Rotación externa del hombro',
    'deskbreak_overhead_reach': 'Alcance alterno hacia arriba',
    'deskbreak_arms_back_chest_stretch': 'Estiramiento del pecho con los brazos abiertos',
}
CUE_EN = 'Not a workout prescription. Range, contact and suitability are unvalidated.'
CUE_ES = 'No es una pauta de ejercicio. El rango, el contacto y la idoneidad no están validados.'

src, dst = sys.argv[1], sys.argv[2]
d = json.load(open(src, encoding='utf-8'))
ids = [e['id'] for e in d['exercises']]
assert set(ids) == set(ES), (set(ids) ^ set(ES))
for e in d['exercises']:
    es = ES[e['id']]
    e['name']['es'] = es
    en_desc = e['description']['en']
    assert en_desc == e['name']['en'] + ' — retargeted illustration for review.', en_desc
    e['description']['es'] = es + ': ilustración adaptada, para revisión.'
    assert e['cue']['en'] == CUE_EN
    e['cue']['es'] = CUE_ES
open(dst, 'w', encoding='utf-8').write(json.dumps(d, ensure_ascii=False, indent=2) + '\n')
print('ok', len(ids))
