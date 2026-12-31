# Checking third parties' PQC readiness

Summarized on 2026-12-06 from *Post-quantum questions to ask your vendors*
(ASD's ACSC with CISA and NSA, 2026-11-04) and its quick-reference list:

- https://media.defense.gov/2026/Nov/04/2004022835/-1/-1/0/POST_QUANTUM_QUESTIONS_TO_ASK_YOUR_VENDORS.PDF
- https://media.defense.gov/2026/Nov/04/2004022978/-1/-1/0/POST_QUANTUM_QUESTIONS_QUICK_REFERENCE_LIST.PDF
- also at https://www.cyber.gov.au/publication/post-quantum-questions-to-ask-your-vendors

The guide is written for procurement teams. For my projects, the "vendors" are
the libraries, base images, cloud and SaaS providers, CAs and app platforms a
project depends on. Use these questions to fill in the "blocked on whom" column
of an audit, and to decide what to watch. Don't email vendors without asking me.

You don't need to ask every vendor every question. Pick by how much crypto the
vendor controls, how sensitive and long-lived the data is, and where the project
is in its transition. A vendor that discusses its constraints openly is a better
sign than one that gives polished answers.

The guide's phases follow ASD's **LATICE** framework: Locate, Assess, Triage,
Implement, Communicate and Educate.

## Locate

- Does the vendor keep an inventory of its cryptographic dependencies, such as a
  CBOM (a cryptographic bill of materials, an extension of an SBOM)?
- Where is cryptography implemented?
- Is any of it hard-coded, fixed, or tied to hardware?
- Do third-party components bring in cryptography of their own?
- How is cryptography updated?
- Do the products rely on hardware roots of trust?
- How is firmware authenticity verified?
- Can firmware and boot be updated to accept PQC signatures?

## Assess

- Which customer data flows rely on traditional asymmetric cryptography?
- What does the product assume about how long the data it handles must stay
  protected, and can customers configure that?
- Is there a documented assessment of the product's quantum risk?
- Does it treat signing, encryption and authentication risks separately?
- Can customers choose stronger settings today?
- Which authentication mechanisms rely on traditional asymmetric cryptography?

## Triage

- Which products will be PQC-ready early enough for customers to roll out before
  the end of 2030?
- Which components need hardware replacement or re-architecture?
- Does the vendor support PQ/T hybrid modes as a temporary step, and when will
  it move to PQC-only?
- How does it weigh customer risk when prioritizing?
- What governance oversees its transition?

## Implement

- Which PQC algorithms will it support, and when will they be generally
  available?
- Is the PQC implementation production-ready?
- How are its cryptographic libraries validated and maintained?
- How will key management, certificate sizes and lifecycles change?
- How do customers turn PQC on?
- Is PQC included in the base license?

## Communicate and educate

- How are customers told about cryptographic changes?
- Are there customer-ready transition guides?
- How will traditional cryptography be deprecated, including any temporary
  hybrid use?
- Are support and engineering staff trained for PQC?
- Does the roadmap fit the guidance and support transition by the end of 2030?
- Does the vendor follow or take part in PQC standards work?

## Other points from the guide

- **Embedded cryptography is the slowest part.** Building management, access
  control, OT, IoT and network devices often have cryptography that is hard to
  update and tied to long asset lifecycles.
- **The guide expects hybrid modes to be temporary.** Vendors should say when
  they will drop the hybrid and go PQC-only.
- **The guide works to the end of 2030** (taken from ASD's own targets) as the
  date by which vendor offerings should be ready. It predates NIST's 2026-12-30
  dates, so also ask: **when will the product stop using P-256, Ed25519 and
  other curves under 384 bits** (disallowed after 2027-12-31), and does it use
  DSA, DH groups 22 to 24 or pairings anywhere?
