## ADDED Requirements

### Requirement: A windup that missed its impact is not shown held on the impact frame

The attack visual state SHALL report idle for an attack whose phase is still windup while its attack clock is already past the impact point (the impact tick did not strike). It SHALL NOT report a full windup for that attack, so the frontend does not hold the pose on the impact frame. This is render-only: damage, projectile, impact timing, cancellation rules, and cooldown accounting SHALL NOT change.

#### Scenario: impact tick misses the strike branch
- **WHEN** a hero's windup clock crosses the impact point on a tick where the strike is not performed (movement priority, casting, recalling, no target, or still turning)
- **THEN** the attack visual state for that hero reports idle from that tick until the next windup starts
- **AND** no projectile, damage, or hit outcome is produced by this change

#### Scenario: windup before the impact point is unchanged
- **WHEN** a hero is in windup and its clock has not reached the impact point
- **THEN** the attack visual state reports windup with the elapsed time and duration as before, including its paused and critical flags

#### Scenario: backswing after a real impact is unchanged
- **WHEN** a hero's attack struck at impact and is in backswing
- **THEN** the attack visual state reports backswing with its elapsed time as before
