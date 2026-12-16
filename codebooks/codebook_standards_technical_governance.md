# Codebook: AI standards

Version 2, 14 December 2026. Revised after the trial round.

Each standard gets four codes, 1 (yes) or 0 (no). They are independent of
each other: a standard can be both technical and governance.

## The four columns

| Column | Code 1 if a substantial part of the standard is about | Typical content |
|---|---|---|
| `technical` | how a system is built, performs, connects or is tested | requirements, architectures and frameworks for a system, interfaces, data formats, protocols, algorithms, performance, test methods |
| `governance` | how organisations or people should manage, oversee or take responsibility for systems | organisational management systems, risk management, ethics, transparency, accountability, human oversight, impact assessment, audit, certification, licensing, procurement |
| `foundational` | terms, concepts or classifications that other standards build on | vocabularies, glossaries, taxonomies, ontologies |
| `about_ai` | AI or machine learning: as the subject, or as a main part of what is specified | machine learning, neural networks, language models, AI systems, AI-based functions such as image recognition |

## General rules

1. **Substantial, not mentioned.** Code 1 only if the topic is a substantial
   part of what the standard covers. A technical standard that mentions risk
   or privacy in passing gets `governance` = 0.
2. **Ask who must do what to follow it.** Build, connect or test a system in a
   certain way: `technical`. Organise, document, audit or oversee it in a
   certain way: `governance`. Both, to a substantial degree: 1 on both.
3. **At least one 1** across `technical`, `governance` and `foundational`.
   If nothing fits well, choose the closest and write why in `notes`.
4. **`about_ai` is separate.** It does not affect the other three, and they
   do not affect it. A general web protocol is `technical` = 1,
   `about_ai` = 0.
5. **Use only the text in the sheet** (name, title and summary). Do not look
   the standard up: the LLM sees the same text, so all coders judge the same
   thing. If only a title is given, judge from the title.
6. **Do not leave blanks.** If unsure, choose, and write "unsure" in `notes`.

## Rules for specific kinds of standards

1. **Requirements, frameworks and architectures for a system** are
   `technical` only, even if the title says "management". "Management" often
   means what a system does (managing a network, equipment or data), not how
   people oversee it. `governance` needs rules aimed at people or
   organisations.
2. **Evaluation.** Measuring how well a system works (performance, quality,
   efficiency, robustness) is `technical`. Assessing its impact on people,
   society or the environment is `governance`.
3. **Audit, certification, licensing and procurement** are `governance`. They
   are also `technical` if the document itself specifies tests.
4. **Overviews, surveys and reports.** Code what they are about, as for any
   other standard. An overview of ethical concerns is `governance`; an
   overview of computing hardware is `technical`. Use `foundational` only if
   the document mainly defines or organises terms and concepts. If it has no
   clear topic, choose the closest code and write a note.
5. **Protocols** are `technical`, even if they define terms.
6. **About AI needs a sign of AI in the text:** AI or machine learning named as
   the subject or a main part, automated driving, or machines that learn,
   reason or decide. "Smart", "intelligent" or "automated" alone is not
   enough, and neither is being relevant for AI. AI as one item in a long
   list is `about_ai` = 0.

## Borderline cases

| Case | Code |
|---|---|
| Security, privacy or robustness: a method, mechanism or test | `technical` = 1 |
| Security, privacy or robustness: processes, roles or responsibilities | `governance` = 1 |
| Ethics or bias standard that also specifies measures or tests | `technical` = 1 and `governance` = 1 |
| Definitions section inside a standard about something else | `foundational` = 0 |
| Robotics, automation, big data or knowledge graphs with no sign of AI or machine learning in the text | `about_ai` = 0 |

## Examples

| Standard | technical | governance | foundational | about_ai |
|---|---|---|---|---|
| IEEE 2941-2021, AI model representation | 1 | 0 | 0 | 1 |
| ITU-T F.748.78, requirements for foundation model training and inference clusters | 1 | 0 | 0 | 1 |
| ITU-T M.3364, requirements for a smart maintenance management function | 1 | 0 | 0 | 0 |
| IETF RFC 9110, HTTP semantics | 1 | 0 | 0 | 0 |
| ISO/IEC 42001:2023, AI management system | 0 | 1 | 0 | 1 |
| ISO/IEC 42006:2025, bodies that audit and certify AI management systems | 0 | 1 | 0 | 1 |
| ISO/IEC TR 24368:2022, overview of ethical and societal concerns | 0 | 1 | 0 | 1 |
| IEEE 7001-2021, transparency of autonomous systems | 1 | 1 | 0 | 1 |
| ISO/IEC TR 24028:2020, overview of trustworthiness in AI | 1 | 1 | 0 | 1 |
| ISO/IEC 22989:2022, AI concepts and terminology | 0 | 0 | 1 | 1 |
| IEEE 1872-2015, ontologies for robotics (knowledge representation and reasoning in robots) | 0 | 0 | 1 | 1 |

None of these are in the warm-up or validation samples.

## Procedure

1. **Trial (40 standards), done 14 December 2026.** 20 drawn at random and 20
   likely to be borderline, coded by coder 1 and by Gemini with version 1 of
   this codebook. Agreement: technical 78%, governance 70%, foundational
   88%, about_ai 85% (kappa 0.57, 0.42, 0.63, 0.63). The disagreements led
   to the rules for specific kinds of standards in version 2.
2. **LLM.** Claude Opus 5.5 codes all 595 standards with the final codebook
   as its instructions (`02a_llm_coding_technical_governance.R`). Model,
   prompt and output are saved in `technical_governance/` in the data folder.
   A second run, to see how stable the codes are, is optional.
3. **Review.** We read through the output and correct what is wrong, starting
   with the standards Claude marked as unsure. The `technical` code decides
   which standards the patents are compared with, so errors there matter
   most. There is no separate validation with two coders and no agreement
   figures beyond the trial. Decided on 15 December 2026.
   Left out of the patent comparison: 12 roadmaps, use case collections and
   overviews that are coded `technical` only because nothing else fitted
   (decided 15 December 2026), and 11 ITU publications that are later versions
   of a focus group report in the data. The first version is kept, because its
   date is closest to when the content became public. The read-through gave 13
   corrections. All three lists are in `02a_llm_coding_technical_governance.R`, under "Corrections". The
   final codes are in `ai_standards_technical_governance.csv` in the data folder.

The line above about the warm-up and validation samples is left as it was,
because it was part of the instructions the LLM was given.
