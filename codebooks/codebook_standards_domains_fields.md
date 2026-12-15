# Codebook: domains and fields of the standards

DRAFT, version 4, 15 December 2026. Separate from `codebook.md` (technical,
governance, foundational, about AI), which does not change.

**Purpose.** To compare patents and standards that are about the same kind of
thing. The list starts from WIPO (2019), is tried on the 589 standards, is
adjusted to what shows up there, and is then translated into patent codes.

**AI is understood broadly.** The patents are selected with WIPO's broad
definition, which covers functions such as image recognition, automated driving
and speech whether or not a patent names AI. The standards are coded the same
way: by what the technology does, whether or not the text names AI.

Each standard gets:

- **domain**: what the technology does. One, or two if both are a substantial part.
- **field**: where it is used. One, or two if both are a substantial part.

Put the most important one first. Give a specific domain whenever there is a
reasonable basis for it (rules 4 and 6).

## Domain: what the technology does

| Code | Use it for |
|---|---|
| `computer_vision` | recognising, analysing, improving or coding images and video, biometrics such as face recognition, character recognition, augmented and virtual reality, digital humans |
| `nlp` | understanding or producing text: question answering, chatbots, translation |
| `speech_audio` | recognising or producing speech, recognising speakers, analysing other sound |
| `robotics` | robots and how they perceive and act |
| `control_methods` | steering, monitoring and controlling machines, vehicles or processes, including automated driving |
| `planning_scheduling` | planning actions, allocating tasks or resources |
| `predictive_analytics` | predicting, diagnosing or detecting from data, recommender systems |
| `knowledge_reasoning` | knowledge graphs, ontologies, expert systems |
| `distributed_ai` | AI spread over several parties or machines: federated learning, models split between devices, agents that cooperate |
| `generative_models` * | foundation models, large language models and generative AI |
| `machine_learning` * | the technology itself, with no particular function: models, training, data for training, testing of models, AI chips, compilers, frameworks and platforms |
| `general_ai` * | what is left about AI in general: ethics, management, organisations, terms, overviews of many uses |
| `no_domain` * | last resort: the standard specifies neither AI nor any of the functions above, for example ordinary protocols, data formats, interfaces and equipment |
| `other` * | a function typical of AI that fits none of the above; name it in the note |

## Field: where it is used

| Code | Use it for |
|---|---|
| `network_operation` * | running telecommunication networks: architecture and signalling of mobile networks, management, maintenance, automation, slicing, quality of service |
| `telecommunications` | other telecommunications: equipment, communication services, broadcasting, web and internet protocols |
| `iot_smart_cities` | Internet of things, edge computing for connected devices, smart cities |
| `life_medical` | health, medical devices, biology |
| `transportation` | vehicles, automated driving, traffic, drones, aviation |
| `security` | cybersecurity, encryption, authentication, privacy, surveillance |
| `industry_manufacturing` | factories, industrial inspection, logistics |
| `energy_management` | power supply, power grids, saving energy |
| `environment` * | climate, emissions, life cycle and waste, water, natural disasters |
| `agriculture` | farming, fish farming, forestry |
| `education` | teaching and learning |
| `business_finance` | customer service, e-commerce, business processes, employment, banking, insurance |
| `personal_devices_hci` | user interfaces, home devices, digital humans, emotion recognition |
| `media_entertainment` | coding, production and delivery of images, video and audio, games |
| `government_law` | public services, public decisions, law and regulation |
| `computing_infrastructure` * | cloud platforms, data centres, chips, servers, big data systems, software development, systems for building, managing or running AI models |
| `no_field` * | for use anywhere, no particular field |
| `other` * | a field that fits none of the above; name it in the note |

\* Added by us. The others are from WIPO's lists, some with a new name or a
wider or narrower meaning.

## Rules

1. **Substantial, not mentioned.** Code what the standard is about. Examples
   or possible uses named in passing do not count.
2. **The organisation is not a field.** Many standards come from the ITU, a
   telecommunications body. Code `network_operation` or `telecommunications`
   only if that is what the standard is about.
3. **Domain and field are separate.** A drone controlled by AI is
   `control_methods` in `transportation`. Traffic prediction in a mobile
   network is `predictive_analytics` in `network_operation`.
4. **Choose the specific over the general.** Go down this list and stop at the
   first that fits: a particular function, `machine_learning`, `general_ai`,
   `no_domain`. Use `no_field` only if no field fits. `general_ai`, `no_domain`
   and `no_field` are not combined with another code of the same kind.
5. **Standards about one technology.** Testing, safety, ethics, data, file
   formats, reference software or management of one technology gets the domain of
   that technology. A safety protocol
   for automated driving is `control_methods`, a test of face recognition is
   `computer_vision`, and so is the file format of an AI image coder.
6. **Infer the most likely function.** If AI or a system has a clear task, code
   the function that most likely does it, even if the text does not name it, and
   mark the domain as inferred.
   - Diagnosing illness is `predictive_analytics`, or `computer_vision` if it is
     clearly about images, such as radiology, dermatology or endoscopy.
   - Network quality, faults and analysis are `predictive_analytics`.
   - Allocating network resources is `planning_scheduling`.
   - Monitoring and controlling a physical system is `control_methods`.

   Do not infer a function if there is no task to go by, as in ethics for AI in
   dentistry or an overview of AI in farming.
7. **Generative models.** Use `generative_models` if the standard is about
   foundation models or generative AI as such. If it is about one use, put that
   first: a digital human built on a foundation model is `computer_vision`,
   then `generative_models`.
8. **Function, not the word AI.** Code the function even if the text does not
   name AI: a digital twin that finds traffic problems in advance is
   `predictive_analytics`. The function must be a substantial part of what the
   standard specifies, not only of the surrounding system. Words such as
   "smart", "intelligent", "big data" or "digital twin" are not functions in
   themselves: without AI, a function or a task to infer one from, use
   `no_domain`, but still code the field. Autonomous networks count as AI.
9. **Security protocols.** Login, token, signature and encryption standards for
   the web are `security` only, without `telecommunications`.
10. **Energy or environment.** Power supply and saving electricity are
    `energy_management`. Emissions, materials, waste and wider sustainability
    are `environment`.
11. **Use the name, title and summary.** Do not look anything up.
12. **"Unsure"** is only for real doubt: two codes fit about equally well, or
    the text is too short to tell. Choose the closest, write "unsure" in the
    note and name the alternative. A text that does not mention AI is not in
    itself a reason to be unsure, and neither is `no_domain` or an inferred
    function.

## Examples

| Standard | Domain | Field |
|---|---|---|
| IEEE 2945-2023, face recognition | `computer_vision` | `security` |
| ITU-T F.743.1, intelligent visual surveillance | `computer_vision` | `security` |
| ITU-T T.840.1, JPEG AI image coding | `computer_vision` | `media_entertainment` |
| ITU-T T.840.5, JPEG AI file format | `computer_vision` | `media_entertainment` |
| ITU-T Y.4225, digital twin for transport, finds problems in advance | `predictive_analytics` | `transportation` |
| ITU-T F.748.15, digital human application systems | `computer_vision` | `personal_devices_hci` |
| IEEE 3168-2024, robustness of language processing services | `nlp` | `no_field` |
| ITU-T F.746.3, question answering service | `nlp` | `no_field` |
| ITU-T F.749.13, AI flight control of drones | `control_methods` | `transportation` |
| ITU-T FGAI4AD-01, automated driving safety data protocol | `control_methods` | `transportation` |
| IEEE 2660.1-2020, industrial software agents | `distributed_ai` | `industry_manufacturing` |
| IEEE 3652.1-2020, federated machine learning | `distributed_ai` | `no_field` |
| IEEE 2807.2-2024, knowledge graphs for financial services | `knowledge_reasoning` | `business_finance` |
| ITU-T F.748.44, benchmark for foundation models | `generative_models` | `no_field` |
| IEEE 3549-2026, systems for running large language models | `generative_models` | `computing_infrastructure` |
| ITU-T F.781.2, quality of AI for medical diagnosis (inferred) | `predictive_analytics` | `life_medical` |
| ITU-T Y.3175, machine learning for network quality of service (inferred) | `predictive_analytics` | `network_operation` |
| ITU-T L.1305, data centre management with AI (inferred) | `control_methods` | `computing_infrastructure`, `energy_management` |
| ITU-T Y.4237, digital twin for monitoring and controlling water systems (inferred) | `control_methods` | `environment` |
| ITU-T Y.3172, architecture for machine learning in future networks | `machine_learning` | `network_operation` |
| ISO/IEC 5259-1:2024, data quality for machine learning | `machine_learning` | `no_field` |
| ISO/IEC TS 12791:2024, reducing bias in machine learning tasks | `machine_learning` | `no_field` |
| ITU-T F.748.11, benchmark for neural network processors | `machine_learning` | `computing_infrastructure` |
| ITU-T FG-AI4H TG-Dental Output 3, ethics of AI in dentistry | `general_ai` | `life_medical` |
| ISO/IEC 23894:2023, AI risk management | `general_ai` | `no_field` |
| ITU-T M.3364, smart maintenance management for telecommunications | `no_domain` | `network_operation` |
| IETF RFC 7515, JSON web signature | `no_domain` | `security` |
| ITU-T J.1631, network requirements for delivering virtual reality | `no_domain` | `media_entertainment`, `telecommunications` |
| IETF RFC 9110, HTTP semantics | `no_domain` | `telecommunications` |
| ITU-T Q.5029, data interfaces for fish farming with intelligent edge computing | `no_domain` | `agriculture`, `iot_smart_cities` |

About Q.5029: intelligent edge computing uses AI, but the standard specifies
which data are stored and the interfaces for creating, reading, updating and
deleting them. Any AI function is in the surrounding system, not in what is
specified.

## Procedure

We work in rounds and change the list as we learn what is in the standards.

1. **Test on a sample.** Claude Opus 5.5 codes 60 randomly drawn standards, with
   a short reason and a free description of the topic for each
   (`02b_llm_coding_domain_field.R`). Each round is saved under its own name, with the
   prompt.
2. **Go over the output and adjust** the list and the rules. Repeat step 1 until
   little needs changing.
3. **Code all 589 standards** with the final codebook, and correct the codes by
   hand. Read closely: everything marked "unsure" or `other`, and every standard
   in a small group. Skim the rest. Merge small groups. Settle the list before
   looking at any country results.
4. **Translate to patent codes.** Each group on the final list gets CPC and IPC
   codes. Patents in a domain or field without standards are kept as "not
   covered", not moved to the closest group.

**For the paper:** the list was developed from WIPO (2019) in rounds, and the
standards were coded by an LLM and reviewed by an author.

## Changes

**Version 4**, after 60 sampled standards coded with version 3. The aim is to
give as many standards as possible a specific domain:

- `general_ai` is split: `machine_learning` is the technology itself.
- The most likely function is inferred from the task, and marked (rule 6).
- `no_domain` is a last resort (rule 4).

**Version 3**, after 60 sampled standards coded with version 2:

- **Domain is coded by function, whether or not the text names AI**, to match
  how the patents were selected. `no_ai` became `no_domain` (rule 8).
- All parts of a standard for one technology get the same domain (rule 5).
- Systems for building and running AI models are `computing_infrastructure`.
- Architecture and signalling of mobile networks are `network_operation`.

**Version 2**. Version 1 was tried on 84 standards, and all 589 titles were read for themes.

- **New:** `generative_models` (foundation models, large language models) and
  `network_operation` (split from `telecommunications`).
- **Wider:** `distributed_ai` takes federated learning, `speech_audio` other
  sound, `media_entertainment` the coding of images, video and audio.
- **Merged:** banking with business, government with law.
- **Removed, no or hardly any standards:** military, arts and humanities,
  document management, cartography, physical sciences. Use `other`.
- **Renamed:** WIPO's "networks" is now `iot_smart_cities`.
- **Rules:** 5, 6, 7, 9, 10 and 12 are new.

## Source

WIPO (2019), *Technology Trends 2019: Artificial Intelligence*, data collection
method, section 6, "AI application fields" and "AI functional applications".
