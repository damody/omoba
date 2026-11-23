## ADDED Requirements

### Requirement: A clip can carry one tracked, aimed and checked weapon per hand

The weapon mocap pipeline SHALL support, for a clip listed in `flowhmr_styles.lua` `OFFHAND`, a second weapon held in the other hand. The second weapon SHALL be derived from the hero's weapon settings (a mirrored `both_hands` weapon, or a set weapon marked `offhand`). Each hand's weapon SHALL be tracked from the source video with its own colour set, aimed on its own hand bone, captured in the diagnostic render, and checked by the weapon checker on its own. A clip SHALL pass only when both hands' weapon checks pass.

#### Scenario: dual pistols
- **WHEN** a nohime clip is listed in `OFFHAND` and its colour table has `<clip>` and `<clip>#l`
- **THEN** the right and left pistols are tracked separately, both hand bones are aimed, both are captured, and the checker reports each hand separately

#### Scenario: katana in the right hand, gun in the left
- **WHEN** a date_masamune clip is listed in `OFFHAND`
- **THEN** the katana is the main weapon on `hand_r` and the gun set (`offhand`) is the second weapon on `hand_l`

#### Scenario: invalid combination
- **WHEN** the main weapon is held two-handed, or the hero has no off-hand weapon, or has both a mirrored and an offhand set weapon
- **THEN** the pipeline stops with an error instead of guessing

### Requirement: Clips not opted in are unchanged

For a clip not listed in `OFFHAND`, the tracking, retarget, diagnostic, check and import outputs SHALL be identical to those before this change. Delivered weapon clips SHALL be re-run as a regression and compared value for value.

#### Scenario: delivered single-weapon clip
- **WHEN** a delivered single-weapon clip is retargeted and checked with the new tools
- **THEN** its retarget result, weapon check result and body check result equal the baseline produced by the previous tools
