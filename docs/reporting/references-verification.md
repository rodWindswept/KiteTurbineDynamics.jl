# References verification: the source pass on `references.bib`

**Slug** `references-verification`

**Date** 2026-10-08. **Status** PASS, 15 of 18 checked, 3 open. **Owner** @science-writer. **Readers** the report room, @author, @hermes.

Addendum (2026-11-27, hermes seat, founder call 1 option A): the two
2026-11-27 review references join the checked table above. Both DOIs
were read from their publisher pages on 2026-11-27. The checked count
reads 19 of 21. The two unpublished entries (Hancock, Tveide) stay as
they were.

## 1. Scope and method

This record covers the verification pass on `docs/reporting/references.bib` (seed `a7ca235`). The pass ran on 2026-10-08.

- I re-read every DOI from Crossref and compared each field with the entry.
- I fetched every URL again and checked it against the named work.
- I read the chapter title of Read (2018) from the publisher page-one preview PDF.
- No value passed on the seed notes. Every value passed on its own record.

Result: 15 of 18 entries verified. Three entries hold no public source yet. They stay `[pending]` and wait on a room decision (section 4).

## 2. The 15 checked entries

| Entry | Source read | Result |
|---|---|---|
| `loyd1980crosswind` | Crossref, `10.2514/3.48021` | J. Energy 4(3):106-111, 1980. The title note holds. |
| `cherubini2015airborne` | Crossref, `10.1016/j.rser.2015.07.053` | RSER 51:1461-1476, 2015. |
| `diehl2013airborne` | Crossref, `10.1007/978-3-642-39965-7_1` | Springer Berlin Heidelberg, pages 3-22, 2013. |
| `trevisi2020unified` | Crossref, `10.1016/j.renene.2020.07.129` | Renewable Energy 162:893-907, 2020. The record note holds. |
| `vanderburg2022dominant` | Crossref, `10.3390/en15197291` | Energies 15(19):7291, 2022. |
| `vandekaa2021exploring` | Crossref, `10.1016/j.jclepro.2021.128918` | J. Clean. Prod. 321:128918, 2021. |
| `pereira2023review` | Crossref, `10.3390/en16010351` | Energies 16(1):351, online 28 December 2022. The year note holds. |
| `flather1895rope` | archive.org item `ropedrivingtreat00flatrich` | Item live. Title and author match. |
| `tulloch2023tensile` | Crossref, `10.3390/en16062610` | Energies 16(6):2610, online 9 March 2023. The year note holds. |
| `benhaiem2018rotating` | Crossref, `10.1007/978-981-10-1947-0_22` | Springer Singapore, pages 539-577, 2018. |
| `read2018kitenetworks` | DOI record and page-one preview | Pages 515-537, 2018. Title ruling: section 3, item 4. |
| `joshi2025system` | Crossref, `10.5194/wes-10-695-2025` | Wind Energy Science 10(4):695-718, 2025. |
| `aull2020design` | Crossref, `10.3390/automation1010001` | Automation 1(1):1-16, 2020. The DOI note holds. |
| `joshi2023value` | Crossref, `10.3390/en16042075` | Energies 16(4):2075, 2023. |
| `weber2021challenges` | energy.gov PDF and the OSTI record `10.2172/1813974` | Both live. The companion DOI resolves to "Airborne Wind Energy", August 2021. The same DOE URL stands in the reference list of `joshi2025system`. |
| `wacker2023newmodel` | IOPscience record page, `10.1088/1742-6596/2626/1/012011` | JPCS 2626(1):012011, 2023, EERA DeepWind 2023. Authors, journal and volume match. The WES 2024 reference list cites the same entry. Verified 2026-11-27. |
| `sanchezarriaga2024dynamic` | Copernicus WES article page, `10.5194/wes-9-1273-2024` | WES 9:1273-1287, 2024. All four authors, the title, the page range and the DOI match. Verified 2026-11-27. |

## 3. Corrections and rulings applied

1. **Tulloch year.** The journal record stands: Energies 16(6):2610, 9 March 2023. The seed note carries the point. No change to the entry.

2. **Aull DOI.** The entry keeps the registered form. The corpus form carries an extra zero and does not resolve.

3. **Trevisi record.** The entry keeps the DOI record: volume 162, 2020. The 2021 range belongs to the companion paper.

4. **Read (2018) title.** The printed chapter reads "Kite Networks for Harvesting Wind Energy". The page-one preview carries the space. The Springer HTML page and the Crossref record render "HarvestingWind", with no space. Ruling: the citation follows the printed form. The entry carries that form now, and the note keeps the quirk.

## 4. The three entries without a public source — settled 2026-10-17 (founder)

### 4.1 `ranneberg2014rotokite` — DROPPED

Founder ruling 2026-10-17: EnerKíte is a pumping/yo-yo company. The
"rotary momentum frame" attribution in the draft does not hold, and the
report has no solid use for the citation. The `.bib` entry and the §1
prose line were both removed.

### 4.2 `jamieson` — UPGRADED to a peer-reviewed source

Founder ruling 2026-10-17: keep, prefer the original published work. A
public, peer-reviewed source was located: Jamieson, P. and Branney, M.
(2012), "Multi-rotors; a solution to 20 MW and beyond?", Energy Procedia
24:52-59, DOI 10.1016/j.egypro.2012.06.086 (135 citations, ScienceDirect).
The 2024 Glasgow deck entry was replaced by `jamieson2012multirotor`.

### 4.3 `hancock2024bladelens` — KEPT on the weaker standard

Founder ruling 2026-10-17: keep with a weaker standard. No published
equivalent was located (Hancock is a career blade engineer at LM Wind
Power). The entry now records "slides held, no public archive" in the
note, and the `.bib` comment marks the weaker standard.

## 5. Gate statement

The 16 checked entries pass the references gate. The Hancock entry stands
on the weaker standard with an explicit no-public-archive note. Ranneberg
is dropped.

## 6. Unterweger entry and the section 8 render (2026-10-21)

The founder ruled the DOI standard on 2026-10-21 (return 3, comment 14).
Section 8 prints the rendered bibliography now, and the builder seat ran the rebuild.

- The Unterweger entry joined on the same ruling (return 3, comment 98). The URL resolves. The page prints no year, so the year field reads n.d.

- The render numbers by first appearance. Entries 1 to 10 match the body order. Entries 11 to 18 keep the file order.

- The checked count moves from 16 to 17: sixteen from the 2026-10-08 pass plus Unterweger, checked by URL.

## 7. Hancock cites as unpublished (2026-10-21)

The founder ruled the one residual call: the entry without a public DOI cites as unpublished. The weaker-standard label from 2026-10-17 ("slides held, no public archive") leaves the report entry and the note. Both now read "Unpublished". The `.bib` comment records both rulings. Section 4.3 above stays as the record. This section supersedes its weaker-standard sentence.

## 8. Unterweger entry corrected from the artefact (2026-10-21)

Section 6 recorded the year as `n.d.` because the someawe.org page prints no year.
The artefact prints one on every page.
The PDF in the corpus reads `Master's Thesis Presentation` on the title slide.
The same slide reads `January 31, 2022`, and every footer repeats the date.
Page one reads `1 / 47`.
The document metadata records a CreationDate of 31 January 2022.

The wiki note carries 2021 in its header.
No page of the artefact prints 2021.

The printed form wins over the page, per the gate rule.

- The entry now reads `Master thesis presentation`, year 2022, and 47 slides in the note.

- The checked count stays 17.
The entry was already inside it on a resolving URL.
This pass upgrades the evidence from a live URL to an artefact read.
It adds no entry.

- The draft section 8 line took this form at v0.84, landed by the draft owner in the same session.
The render follows this entry.

Gate statement: the entry passes on its own artefact read.
No other entry moves.

## 9. No number from a span-less graph (2026-10-21)

The Unterweger rotary graph invents numbers.
This section records the rule and the class behind it.

The graph `CyclicPitch_Rotary.rotary.graph.json` holds 17 nodes.
Not one node carries `evidence_span`, `locator` or `span`.
Four of its readings trace to figures rather than to prose.

- Pitch range `0.5° to 15°`.
The bounds are axis ticks on a plotted curve.
The deck prints βc = 2.25, 4.5, 6.75 and 9° at L553 to L567.

- A nominal `100 rpm`.
That value is a tick inside the speed axis at L581.

- Tether stiffness at `1.2 Nm/deg`.
No number exists in the deck.
L77 reads "energy transmission by a torsionally stiff structure".

- A pod on the ground.
The figure at L97 to L102 lists the pod between the rotor and the torque tether.
The pod flies.

The wind envelope has no source.
`m/s` returns 0 hits across 963 lines.
The rig is wall-mounted and motor-driven.
Wind is the wrong control variable for it.

The class is wider than the one file.
The tree holds 1,192 `*.graph.json` files, and 13 are rotary.
Four carry nodes and no span field on any node.

| File | Nodes |
|---|---|
| `AWEC2026_PowerEfficiency.rotary.graph.json` | 15 |
| `CyclicPitch_Rotary.rotary.graph.json` | 17 |
| `Dynamic_Tensegrity.rotary.graph.json` | 23 |
| `Tulloch_PhD.rotary.graph.json` | 8 |

All four come from one extractor schema, and that schema has no span key.
The K1 graph for this same document holds 11 nodes.
All 11 carry a span.
So the fault sits in the rotary extractor and not in the text read.
The same paper reaches this report by two paths, and a sweep can audit only one of them.

Rule: no number enters the draft from a graph node without a span field.
Neither the draft nor any record file uses a `*.rotary.graph.json` as a source.
The report quotes nothing from the four.

If section 6.1 ever quotes a number from this source, only these survive.
Each one keeps its class.

- βc 2.25, 4.5, 6.75 and 9°: printed labels at L553 to L567.

- Rotor speed 60 to 110 min⁻¹ on the Alicante plots.

- Test-rig speed 60 to 120 min⁻¹ at L743 to L750.
The Alicante top is 110, so one range of 60 to 110 clips the test rig by 10 min⁻¹.

- Moment magnitude: a plot read, bounded by its axis.
The Alicante axis runs 0 to 6 N m at L566 to L579.
The test-rig axis runs −0.6 to 0.6 N m at L749 to L755.
The deck prints no measured moment as text.

- The wind envelope: absent.
No number from that envelope belongs in the draft.

One count correction for the room record.
The K1 graph for this document holds 11 nodes, not 16.
The spurious author node `"2022 1 / 47"` sits in `awes_unified.graph.json`.
The slide header strip bled in at the merge.

The pipeline counts in `docs/agents/domain.md` and `docs/case-notes/01_source_inventory.md` were stale at 586 graph files.
They now read what the tree holds.

## 10. The samara credit under the interim ruling (2026-11-17)

Rod ruled Option A on 2026-11-17.

The closed-forms appendix stays in the release.

The interim credit names Tallak Tveide (private communication, November 2026) and the public samara page (`math.osp.no/parameter-fibers`).

The credit prints in the appendix and in section 8 References.

The 2026-11-06 form stands.

The joint short note comes first.

The public page and the named private communication back it until the note is out.

The `tveide2026samara` entry lands in `references.bib` with the Unpublished label.

The page resolved on 2026-11-17.

This section supersedes nothing.

Where each result prints: the peak-torque identity gloss sits in the appendix beside the Tulloch line.

The second result prints in the appendix in these words: "The geometry cancels out of the torque margin."

The gate 1 receipt (`aero-validator-2026-11-17-gate1-signoff.md`) names both results.

The record file `docs/validation/trpt-reference/12-tallak-tveide-pyramid-nov-2026.md` carries the identity but not the margin words.

The ruling receipt reads `room-responses/hermes-2026-11-17-samara-option-a-ruling.md`.
