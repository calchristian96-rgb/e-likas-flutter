# Relief boxes for families staying in another barangay

A family can stay in a center of another barangay, after a transfer or
because its own centers are full.

## The rule

- **The box comes from the barangay where the family stays.** That
  barangay sees the family in its Relief boxes list with a "From
  Tuburan" label and gives the box from its own confirmed boxes. The
  family's home barangay no longer lists it and cannot give it a box.
- **The need for boxes moves with the family.** For relief, the host
  barangay's need goes up by one family and the home barangay's need goes
  down by one. CSWD therefore dispatches the box to where the family
  actually is.
- **Reports count the family under its home barangay.** Final counts,
  DROMIC and the evacuee figures do not change: the family is still
  counted under its home barangay. Only the relief box is given where the
  family stays.

## How the system decides

"Staying in another barangay" means at least one member is checked in now
(`currently_evacuated`, `inside_center`) at a center whose barangay is not
the family's home barangay. If members are split across barangays, the
earliest check-in decides. A family in a private house (`outside_center`)
always gets its box from its home barangay.

A handout's `barangay_id` is the barangay that gave the box, which is the
host. The family keeps its home `barangay_id`.

Code: `App\Services\BoxRelief\BoxReliefService::stayingElsewhere()`,
`givingBarangay()`, `familiesGivenBy()` and `needs()`.

## For the apps

- `GET /box-relief/rounds/{round}/families` lists the host barangay's
  transferred-in families. Each has `from_barangay: {id, name}`; the
  barangay's own families have `null`. A transferred-in family has
  `purok: null`, because its own purok belongs to the home barangay.
- Each family in that list has `staying_in` (`{barangay, center,
  private_house, other_barangay}`) and `may_give: true`.
- The home barangay sees its families staying elsewhere in
  `staying_elsewhere[]` of the same response, with `staying_in`,
  `gives_box` (the host) and `may_give: false`, and whether the host gave
  the box (`given`, `given_at`). They are not in its figures.
- `POST /box-relief/rounds/{round}/handouts` refuses with 403 when the
  home barangay tries to give a box to a family staying elsewhere.

Full request and response JSON: `docs/apps-api-2026-11-24.md` section 1.
