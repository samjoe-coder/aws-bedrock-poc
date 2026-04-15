# AWS Bedrock Department Knowledge Assistant POC

This repository is a full, working proof of concept for an internal department-aware chatbot on AWS.

It is built to answer questions from department knowledge while keeping users inside their allowed access boundary.

In plain words:

- A user signs in.
- The system learns which departments that user is allowed to see.
- The system searches only those departments.
- The system answers only from the retrieved material.
- If the user asks for something outside their allowed scope, the system refuses.

This README is written as a handoff guide for interns and early-career engineers. You do not need prior experience with AI chatbots, RAG, Bedrock, Cognito, Terraform, or AWS in general. If a term sounds unfamiliar, keep reading. The goal of this file is to explain the project from the ground up.

## Table of Contents

1. [Start Here](#start-here)
2. [What This Project Does](#what-this-project-does)
3. [Architecture at a Glance](#architecture-at-a-glance)
4. [Important Words in Simple English](#important-words-in-simple-english)
5. [Repository Tour](#repository-tour)
6. [How a User Moves Through the System](#how-a-user-moves-through-the-system)
7. [Security Model and Access Control](#security-model-and-access-control)
8. [Knowledge Base and Retrieval Design](#knowledge-base-and-retrieval-design)
9. [Frontend Deep Dive](#frontend-deep-dive)
10. [Backend Deep Dive](#backend-deep-dive)
11. [Terraform Deep Dive](#terraform-deep-dive)
12. [Synthetic Data Deep Dive](#synthetic-data-deep-dive)
13. [Deployment Guide](#deployment-guide)
14. [How to Demo the POC](#how-to-demo-the-poc)
15. [Common Change Scenarios](#common-change-scenarios)
16. [Troubleshooting Guide](#troubleshooting-guide)
17. [POC Limits and Production Gaps](#poc-limits-and-production-gaps)
18. [Code Reading Guide](#code-reading-guide)
19. [Reference Documents](#reference-documents)
20. [Glossary](#glossary)

## Start Here

If you only have 5 minutes, read this section.

### The shortest possible explanation

This project deploys a small internal chatbot system on AWS.

The chatbot uses:

- Amazon Cognito to sign users in and decide which departments they belong to.
- Amazon API Gateway to expose an HTTP API.
- AWS Lambda to run the chat logic.
- Amazon Bedrock Knowledge Bases to search department documents.
- Amazon S3 Vectors to store vectorized knowledge chunks.
- Amazon Bedrock Runtime to generate the final answer.
- Amazon S3 and CloudFront to host the frontend website.
- Terraform to create all infrastructure.

The departments in this demo are:

- HR
- Engineering
- IT
- Finance

The user sees a simple web app. They sign up, pick their department access for the demo, confirm their email, sign in, and then ask questions. The backend uses the user identity to decide what department content can be searched.

### The one-sentence mission of the project

Build a simple internal chatbot that gives helpful answers from department documents without leaking data across departments.

### What makes this project worth studying

This repository is small enough to understand, but real enough to teach several important ideas:

- authentication
- authorization
- serverless APIs
- managed retrieval
- prompt construction
- metadata filtering
- infrastructure as code
- frontend to backend integration

### What to read first if you are new

Read in this order:

1. [Architecture at a Glance](#architecture-at-a-glance)
2. [Important Words in Simple English](#important-words-in-simple-english)
3. [How a User Moves Through the System](#how-a-user-moves-through-the-system)
4. [Security Model and Access Control](#security-model-and-access-control)
5. [Knowledge Base and Retrieval Design](#knowledge-base-and-retrieval-design)
6. [Deployment Guide](#deployment-guide)

## What This Project Does

Imagine a company where each department has its own internal documents.

- HR has benefits rules, onboarding material, and manager guidance.
- Engineering has deployment runbooks, service ownership notes, and incident guides.
- IT has laptop, VPN, and device setup instructions.
- Finance has reimbursement, budget, and invoice process documents.

Now imagine that employees want a chatbot that can answer questions from those documents.

That sounds easy until one very important question appears:

How do we stop the chatbot from answering using documents the user should not see?

That is the main point of this project.

The system solves this by keeping authorization in the request path.

The chatbot does not search the whole knowledge base blindly. It searches only the departments that the signed-in user is allowed to access.

That means:

- an Engineering-only user can search Engineering content
- an HR-only user can search HR content
- a user with HR and Finance access can search both
- a user cannot ask for a restricted HR topic and get an answer from HR if they are not allowed into HR

### What the system returns

The backend returns one of three main outcomes:

1. `answered`
   The system found relevant, authorized material and answered from it.
2. `restricted`
   The user asked for something outside their allowed department scope.
3. `unavailable`
   The system did not find enough relevant authorized knowledge to safely answer.

That is an important design choice. If the system does not have the right evidence, it does not pretend.

## Architecture at a Glance

This section gives the big picture before we go file by file.

### High-level architecture diagram

```mermaid
flowchart LR
    U[User in browser] --> CF[CloudFront]
    CF --> FS[S3 frontend bucket]
    U --> COG[Cognito Hosted UI]
    U --> API[API Gateway HTTP API]
    API --> JWT[JWT Authorizer]
    API --> CHAT[Chat Lambda]
    COG --> POSTCONF[Post-confirmation Lambda]
    POSTCONF --> GROUPS[Cognito Groups]
    CHAT --> KBR[Bedrock Knowledge Base Retrieve]
    KBR --> KB[Bedrock Knowledge Base]
    KB --> DS[S3 documents bucket]
    KB --> VEC[S3 Vectors index]
    CHAT --> GEN[Bedrock Runtime Converse]
    GEN --> U
```

  ### Detailed architecture illustration

  Read this diagram from left to right.

  - The far left is the user and the browser.
  - The middle-left is identity and frontend delivery.
  - The middle is the API and the Lambda backend.
  - The middle-right is the knowledge and model layer.
  - The bottom shows what is created locally before deployment and what Terraform provisions.

  ```mermaid
  flowchart LR
    subgraph UserSide["User Side"]
      User["User"]
      Browser["Browser UI\nindex signup confirm callback chat"]
      Storage["Browser Storage\nlocalStorage and sessionStorage"]
      User --> Browser
      Browser <--> Storage
    end

    subgraph Delivery["Frontend Delivery"]
      CF["CloudFront"]
      FrontBucket["S3 Frontend Bucket\nstatic pages assets generated config.js"]
      CF --> FrontBucket
    end

    subgraph Identity["Identity and Access"]
      HostedUI["Cognito Hosted UI"]
      UserPool["Cognito User Pool"]
      AppClient["Cognito App Client\nOAuth code flow with PKCE"]
      Groups["Cognito Groups\nhr engineering it finance"]
      PostConfirm["Post-confirmation Lambda"]
      HostedUI --> AppClient
      AppClient --> UserPool
      UserPool --> Groups
      UserPool -->|trigger| PostConfirm
      PostConfirm --> Groups
    end

    subgraph APIPlane["API and Application"]
      APIGW["API Gateway HTTP API\nPOST /chat\nGET /health"]
      JWT["JWT Authorizer"]
      Chat["Chat Lambda\nclassify retrieve generate"]
      Logs["CloudWatch Log Groups"]
      APIGW --> JWT
      JWT --> Chat
      Chat --> Logs
    end

    subgraph Knowledge["Knowledge and Models"]
      DocsBucket["S3 Documents Bucket\nsource docs and metadata sidecars"]
      DataSource["Bedrock Data Source"]
      KB["Bedrock Knowledge Base"]
      Embed["Titan Embedding Model"]
      VecBucket["S3 Vectors Bucket"]
      VecIndex["S3 Vectors Index"]
      Runtime["Bedrock Runtime\nNova Lite"]
      DocsBucket --> DataSource
      DataSource --> KB
      KB --> Embed
      KB --> VecIndex
      VecIndex --> VecBucket
    end

    subgraph Provisioning["Provisioning and Local Inputs"]
      Terraform["Terraform"]
      Script["generate-seed-data.ps1"]
      Seed["Local seed-data folder\ngenerated before deploy"]
      Script --> Seed
      Seed -->|uploaded by Terraform| DocsBucket
    end

    Browser -->|load site| CF
    Browser -->|sign in and confirm| HostedUI
    Browser -->|Bearer token and question| APIGW
    Chat -->|retrieve authorized passages| KB
    Chat -->|generate grounded answer| Runtime
    Runtime --> Chat

    Terraform -.creates and configures.-> CF
    Terraform -.creates and configures.-> FrontBucket
    Terraform -.creates and configures.-> UserPool
    Terraform -.creates and configures.-> AppClient
    Terraform -.creates and configures.-> Groups
    Terraform -.creates and configures.-> PostConfirm
    Terraform -.creates and configures.-> APIGW
    Terraform -.creates and configures.-> Chat
    Terraform -.creates and configures.-> DocsBucket
    Terraform -.creates and configures.-> DataSource
    Terraform -.creates and configures.-> KB
    Terraform -.creates and configures.-> VecBucket
    Terraform -.creates and configures.-> VecIndex
  ```

### The same architecture in plain words

There are five big parts:

1. The website
   The frontend is a static website served by CloudFront from an S3 bucket.

2. User identity
   Cognito handles sign-up, email confirmation, sign-in, tokens, and groups.

3. API layer
   API Gateway receives chat requests from the browser and validates the JWT.

4. Chat brain
   A Lambda function decides what the user is allowed to search, retrieves matching knowledge, and asks the model to write a grounded answer.

5. Knowledge layer
   Documents live in S3. Bedrock Knowledge Base ingests them, chunks them, embeds them, and stores vectors in S3 Vectors.

### What each box in the detailed diagram means

| Component | What it is | What it does in this project | Main code or Terraform file |
| --- | --- | --- | --- |
| User | The human using the app | Signs up, signs in, asks questions, reads answers | Browser-facing flow described across [frontend/index.html](frontend/index.html) and [frontend/chat.html](frontend/chat.html) |
| Browser UI | The frontend pages loaded in the browser | Shows sign-up, confirmation, callback, and chat screens | [frontend/app.js](frontend/app.js), [frontend/index.html](frontend/index.html), [frontend/signup.html](frontend/signup.html), [frontend/confirm.html](frontend/confirm.html), [frontend/callback.html](frontend/callback.html), [frontend/chat.html](frontend/chat.html) |
| Browser Storage | Local browser storage | Keeps tokens, OAuth state, PKCE verifier, pending email, and a session ID | [frontend/app.js](frontend/app.js) |
| CloudFront | AWS content delivery service | Serves the frontend securely over HTTPS | [terraform/frontend.tf](terraform/frontend.tf) |
| S3 Frontend Bucket | S3 bucket for static frontend files | Stores HTML, CSS, JavaScript, and generated `config.js` | [terraform/frontend.tf](terraform/frontend.tf) |
| Cognito Hosted UI | AWS sign-in and sign-up pages | Handles the user login experience and redirects back to the app | [terraform/cognito.tf](terraform/cognito.tf) |
| Cognito App Client | OAuth application in Cognito | Supports authorization code flow with PKCE for the browser app | [terraform/cognito.tf](terraform/cognito.tf) |
| Cognito User Pool | User directory | Stores user accounts, passwords, verification state, and custom attributes | [terraform/cognito.tf](terraform/cognito.tf) |
| Cognito Groups | Department membership containers | Represent who can access HR, Engineering, IT, or Finance content | [terraform/cognito.tf](terraform/cognito.tf) |
| Post-confirmation Lambda | Cognito trigger Lambda | Reads `custom:requested_depts` and adds the user to department groups after email confirmation | [lambda/post_confirmation/app.py](lambda/post_confirmation/app.py), [terraform/lambda.tf](terraform/lambda.tf) |
| API Gateway HTTP API | Public backend entry point | Receives `/chat` and `/health` requests from the browser | [terraform/api.tf](terraform/api.tf) |
| JWT Authorizer | API Gateway security layer | Verifies the Cognito JWT before protected requests reach Lambda | [terraform/api.tf](terraform/api.tf) |
| Chat Lambda | Main backend function | Reads claims, enforces department scope, retrieves passages, generates answers, and returns citations | [lambda/chat_handler/app.py](lambda/chat_handler/app.py) |
| CloudWatch Log Groups | AWS logging destination | Stores runtime logs for chat and post-confirmation Lambdas | [terraform/lambda.tf](terraform/lambda.tf) |
| Local seed-data folder | Generated local document set | Holds synthetic department documents before deployment uploads them | Generated by [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1) |
| generate-seed-data.ps1 | PowerShell corpus generator | Creates realistic synthetic documents and metadata sidecars for each department | [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1) |
| S3 Documents Bucket | Source document store | Holds uploaded documents and `.metadata.json` sidecars for Bedrock ingestion | [terraform/data.tf](terraform/data.tf) |
| Bedrock Data Source | Ingestion connector | Tells the Knowledge Base where the documents are stored | [terraform/data.tf](terraform/data.tf) |
| Bedrock Knowledge Base | Managed retrieval service | Parses documents, chunks them, embeds them, and retrieves relevant passages | [terraform/data.tf](terraform/data.tf) |
| Titan Embedding Model | Embedding model used by Bedrock | Converts document chunks into vectors during Knowledge Base ingestion | [terraform/variables.tf](terraform/variables.tf), [terraform/data.tf](terraform/data.tf) |
| S3 Vectors Bucket | Vector storage container | Holds the vector index storage backing the Knowledge Base | [terraform/data.tf](terraform/data.tf) |
| S3 Vectors Index | Searchable vector index | Stores vectorized chunks and metadata for similarity retrieval | [terraform/data.tf](terraform/data.tf) |
| Bedrock Runtime | Text generation service | Writes the final answer from the grounded prompt and retrieved passages | [lambda/chat_handler/app.py](lambda/chat_handler/app.py) |
| Terraform | Infrastructure as code tool | Creates and wires all AWS resources and uploads the frontend and seed data | [terraform](terraform) |

### What the arrows in the diagram mean

- `load site` means the browser is requesting the static frontend from CloudFront.
- `sign in and confirm` means the browser is using Cognito for identity flows.
- `Bearer token and question` means the browser sends the user question plus the signed-in token to the API.
- `retrieve authorized passages` means the chat Lambda calls the Bedrock Knowledge Base with metadata filters that stay inside the user's allowed departments.
- `generate grounded answer` means the Lambda sends the retrieved passages to Bedrock Runtime and asks for a final answer based only on those passages.
- `uploaded by Terraform` means the local synthetic data becomes real cloud input during deployment.
- `creates and configures` means Terraform is not just creating resources. It is also wiring them together.

### A simple story of one question

Here is the full life of one question in simple language:

1. The user signs in.
2. Cognito gives the browser tokens.
3. The browser opens the chat page.
4. The user asks a question.
5. The browser sends the question and the JWT to API Gateway.
6. API Gateway checks that the token is valid.
7. Lambda reads the user claims and learns the allowed departments.
8. Lambda classifies the question to guess useful hints like department, document type, and audience.
9. Lambda builds a retrieval filter that is always limited to authorized departments.
10. Bedrock Knowledge Base returns relevant passages.
11. Lambda builds a prompt using only those passages.
12. Bedrock Runtime writes the final answer.
13. Lambda returns the answer and citations.
14. The browser renders the answer and source cards.

## Important Words in Simple English

This project uses many cloud and AI terms. Here is a very simple explanation of each one.

### What is authentication?

Authentication means proving who you are.

In this project, Cognito authenticates the user. When the user signs in successfully, Cognito issues tokens.

### What is authorization?

Authorization means deciding what you are allowed to access.

In this project, the user may be authenticated but still only allowed to see certain departments.

Example:

- You may be a real signed-in user.
- But if you are only in Engineering, you still should not see HR content.

### What is a JWT?

JWT stands for JSON Web Token.

It is a token that contains identity claims. In this project, the token includes information such as:

- email
- Cognito groups
- requested departments

API Gateway validates the JWT before the backend uses it.

### What is a Knowledge Base?

A knowledge base is a system that helps search documents in a way that is useful for question answering.

In this project, Amazon Bedrock Knowledge Bases does several jobs for us:

- reads documents from S3
- parses them
- chunks them
- creates embeddings
- stores vectors
- returns relevant chunks for a question

### What is an embedding?

An embedding is a numeric representation of text.

It lets the system compare the meaning of a user question with the meaning of document chunks.

You do not need to understand the math to work on this repo. A good mental model is this:

"The system turns text into numbers so similar ideas end up near each other."

### What is a vector store?

A vector store is a place where those numeric text representations are stored so they can be searched later.

This project uses Amazon S3 Vectors.

### What is metadata?

Metadata is data about data.

In this project, metadata tells us things about a document, such as:

- which department it belongs to
- what type of document it is
- who the audience is

That metadata is very important because it helps narrow retrieval.

### What is RAG?

RAG means Retrieval-Augmented Generation.

It is a simple idea:

1. retrieve relevant knowledge
2. give that knowledge to the model
3. ask the model to answer using that knowledge

This project follows that pattern.

### What is grounding?

Grounding means forcing the model to answer from specific evidence instead of making things up.

This project grounds answers by building the final prompt from retrieved passages only.

## Repository Tour

Before we go deeper, let us walk through the folder structure.

### Repository map

```mermaid
flowchart TD
    ROOT[AWS bedrock POC] --> TF[terraform]
    ROOT --> FE[frontend]
    ROOT --> L[lambda]
    ROOT --> S[scripts]
    ROOT --> IAM[iam]
    ROOT --> COST[COST_ANALYSIS.md]
    ROOT --> README[README.md]
    ROOT --> GITIGNORE[.gitignore]
    ROOT --> SEED[seed-data generated locally]

    TF --> TF1[api.tf]
    TF --> TF2[cognito.tf]
    TF --> TF3[data.tf]
    TF --> TF4[frontend.tf]
    TF --> TF5[iam.tf]
    TF --> TF6[lambda.tf]
    TF --> TF7[locals.tf]
    TF --> TF8[outputs.tf]
    TF --> TF9[variables.tf]
    TF --> TF10[versions.tf]

    L --> CHAT[chat_handler/app.py]
    L --> POST[post_confirmation/app.py]
    L --> SHARED[shared/rag.py]

    FE --> FE1[index.html]
    FE --> FE2[signup.html]
    FE --> FE3[confirm.html]
    FE --> FE4[callback.html]
    FE --> FE5[chat.html]
    FE --> FE6[app.js]
    FE --> FE7[styles.css]
    FE --> FE8[config.js.tpl]
```

### What each top-level folder means

#### [terraform](terraform)

This is the infrastructure layer.

If you want to know what AWS resources exist, start here.

Important files:

- [terraform/versions.tf](terraform/versions.tf)
  provider versions and AWS provider config
- [terraform/variables.tf](terraform/variables.tf)
  input knobs for deployment
- [terraform/locals.tf](terraform/locals.tf)
  shared computed values, labels, hints, and Lambda environment variables
- [terraform/cognito.tf](terraform/cognito.tf)
  user pool, app client, groups, hosted UI domain
- [terraform/api.tf](terraform/api.tf)
  HTTP API, JWT authorizer, routes, stage
- [terraform/iam.tf](terraform/iam.tf)
  IAM roles and permissions
- [terraform/lambda.tf](terraform/lambda.tf)
  Lambda packaging and deployment
- [terraform/data.tf](terraform/data.tf)
  S3 document bucket, S3 Vectors index, Bedrock Knowledge Base, data source
- [terraform/frontend.tf](terraform/frontend.tf)
  S3 frontend bucket, CloudFront distribution, runtime config object
- [terraform/outputs.tf](terraform/outputs.tf)
  values printed after `terraform apply`

#### [frontend](frontend)

This is the browser app.

It is intentionally simple. There is no React, Angular, or Next.js here. It is just static pages plus plain JavaScript.

That makes it easy to inspect.

Important files:

- [frontend/index.html](frontend/index.html)
  landing page
- [frontend/signup.html](frontend/signup.html)
  account creation page
- [frontend/confirm.html](frontend/confirm.html)
  email verification page
- [frontend/callback.html](frontend/callback.html)
  OAuth callback page
- [frontend/chat.html](frontend/chat.html)
  chat page
- [frontend/app.js](frontend/app.js)
  almost all frontend logic lives here
- [frontend/config.js.tpl](frontend/config.js.tpl)
  Terraform fills this template with live values

#### [lambda](lambda)

This is the backend application code.

Important files:

- [lambda/chat_handler/app.py](lambda/chat_handler/app.py)
  main chat backend
- [lambda/post_confirmation/app.py](lambda/post_confirmation/app.py)
  Cognito trigger for group assignment
- [lambda/shared/rag.py](lambda/shared/rag.py)
  helper functions for retrieval text extraction and prompt building

#### [scripts](scripts)

This folder contains the seed data generator.

Important file:

- [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1)
  generates the demo document corpus into `seed-data/`

#### seed-data/

This folder is generated locally and ignored by Git.

It is not committed on purpose.

Why?

- it can be recreated from the script
- it is large and noisy in version control
- the generator script is the real source of truth

Terraform uploads every file in this folder into the documents bucket, so the folder must exist before deployment.

#### [iam](iam)

This folder contains helper material for deployment permissions.

Important file:

- [iam/terraform-deployer-policy.json](iam/terraform-deployer-policy.json)
  starter policy for the Terraform deployer identity

## How a User Moves Through the System

This section walks through the life of a user from sign-up to chat response.

### Flow 1: Sign-up and group assignment

```mermaid
sequenceDiagram
    participant User
    participant Browser
    participant Frontend as signup.html + app.js
    participant Cognito
    participant PostLambda as Post-confirmation Lambda
    participant Groups as Cognito Groups

    User->>Browser: Open sign-up page
    User->>Frontend: Enter email, password, departments
    Frontend->>Cognito: SignUp(email, password, custom:requested_depts)
    Cognito-->>User: Send verification code by email
    User->>Frontend: Enter confirmation code
    Frontend->>Cognito: ConfirmSignUp
    Cognito->>PostLambda: Trigger post-confirmation event
    PostLambda->>Groups: Add user to each requested group
    Groups-->>Cognito: Group membership saved
    Cognito-->>Frontend: Confirmation complete
```

### Where this is implemented

- frontend sign-up logic: [frontend/app.js](frontend/app.js)
- Cognito resources: [terraform/cognito.tf](terraform/cognito.tf)
- post-confirmation trigger code: [lambda/post_confirmation/app.py](lambda/post_confirmation/app.py)
- post-confirmation Lambda resource: [terraform/lambda.tf](terraform/lambda.tf)

### What happens in detail

1. The user opens [frontend/signup.html](frontend/signup.html).
2. The user chooses one or more departments using checkboxes.
3. [frontend/app.js](frontend/app.js) calls Cognito `SignUp`.
4. The selected departments are stored in the custom attribute `custom:requested_depts`.
5. Cognito sends a verification code to the user email.
6. The user confirms the code on [frontend/confirm.html](frontend/confirm.html).
7. Cognito triggers the post-confirmation Lambda.
8. The Lambda reads `custom:requested_depts`, normalizes it, and adds the user to matching Cognito groups.

### Why this matters

The chat backend later reads the user groups to decide what departments the user can search.

That makes sign-up important. The selected departments do not just affect the UI. They become the authorization boundary for retrieval.

### Flow 2: Sign-in and token exchange

```mermaid
sequenceDiagram
    participant User
    participant Browser
    participant Home as index.html
    participant HostedUI as Cognito Hosted UI
    participant Callback as callback.html + app.js
    participant Storage as Browser Storage

    User->>Home: Click Sign In
    Home->>HostedUI: Redirect with PKCE challenge
    User->>HostedUI: Enter credentials
    HostedUI-->>Callback: Redirect with auth code
    Callback->>HostedUI: Exchange code for tokens
    HostedUI-->>Callback: access_token, id_token, refresh_token
    Callback->>Storage: Save tokens and parsed profile
    Callback-->>Browser: Redirect to chat.html
```

### Where this is implemented

- sign-in start logic: [frontend/app.js](frontend/app.js)
- callback page: [frontend/callback.html](frontend/callback.html)
- Cognito app client config: [terraform/cognito.tf](terraform/cognito.tf)
- generated frontend config: [frontend/config.js.tpl](frontend/config.js.tpl)

### Important implementation details

- The project uses OAuth 2.0 authorization code flow.
- It also uses PKCE, which helps protect public browser clients.
- The frontend stores auth data in `localStorage`.
- Temporary PKCE values are stored in `sessionStorage`.

### Browser storage keys used by the frontend

These are defined in [frontend/app.js](frontend/app.js):

| Key | Storage type | Purpose |
| --- | --- | --- |
| `department-chatbot-auth` | `localStorage` | saved session with access token, ID token, refresh token, and parsed profile |
| `department-chatbot-oauth-state` | `sessionStorage` | CSRF protection during OAuth flow |
| `department-chatbot-pkce-verifier` | `sessionStorage` | PKCE verifier used in token exchange |
| `department-chatbot-pending-email` | `localStorage` | helps prefill the confirm page after sign-up |
| `department-chatbot-session-id` | `sessionStorage` | lightweight browser session identifier sent with chat requests |

### Flow 3: Asking a question

```mermaid
sequenceDiagram
    participant User
    participant Browser
    participant API as API Gateway
    participant Lambda as Chat Lambda
    participant KB as Bedrock Knowledge Base
    participant Model as Bedrock Runtime

    User->>Browser: Type question
    Browser->>API: POST /chat with Bearer token
    API->>API: Validate JWT
    API->>Lambda: Forward event + claims
    Lambda->>Lambda: Extract allowed departments
    Lambda->>Lambda: Classify question and build filters
    Lambda->>KB: Retrieve relevant passages
    KB-->>Lambda: Return top passages
    Lambda->>Model: Generate answer from passages only
    Model-->>Lambda: Answer text
    Lambda-->>Browser: Answer + citations + status
```

### Where this is implemented

- API routes and authorizer: [terraform/api.tf](terraform/api.tf)
- backend handler: [lambda/chat_handler/app.py](lambda/chat_handler/app.py)
- retrieval helper code: [lambda/shared/rag.py](lambda/shared/rag.py)
- chat page and rendering: [frontend/chat.html](frontend/chat.html), [frontend/app.js](frontend/app.js)

## Security Model and Access Control

This is the most important section in the whole project.

If you understand only one thing well, understand this:

The chatbot is not allowed to retrieve from departments outside the user scope.

### The core rule

Authorization is based on department membership.

Department membership comes from Cognito groups and the `custom:requested_depts` claim.

The backend combines them and keeps only known department names.

That logic lives in [lambda/chat_handler/app.py](lambda/chat_handler/app.py) inside:

- `normalize_groups`
- `extract_allowed_departments`

### Why both groups and custom attribute are read

The project reads both because the token may contain group data and custom attribute data in slightly different ways depending on flow and token shape.

The backend merges both and then normalizes them.

That makes the authorization decision more robust.

### Authorization decision diagram

```mermaid
flowchart TD
    A[Incoming chat request] --> B{JWT valid?}
    B -- No --> X[Blocked by API Gateway]
    B -- Yes --> C[Lambda reads claims]
    C --> D{Allowed departments found?}
    D -- No --> R1[Return restricted no-department-membership]
    D -- Yes --> E[Classify question]
    E --> F{Greeting only?}
    F -- Yes --> G[Return greeting payload]
    F -- No --> H{Sensitive keyword matches a department user does not have?}
    H -- Yes --> R2[Return restricted sensitive-keyword-guard]
    H -- No --> I{Requested department outside allowed scope?}
    I -- Yes --> R3[Return restricted requested-department-outside-authorization]
    I -- No --> J[Build retrieval filter using allowed departments]
    J --> K[Retrieve passages]
    K --> L{Enough relevant passages found?}
    L -- No --> M[Try fallback retrieval]
    M --> N{Fallback found enough?}
    N -- No --> U[Return unavailable]
    N -- Yes --> O[Generate grounded answer]
    L -- Yes --> O
    O --> P[Return answered with citations]
```

### Important security idea: routing is not the security boundary

The backend tries to infer useful hints from the question, such as:

- department
- document type
- audience

But those hints are not what keeps the system safe.

The real safety boundary is the allowed department list taken from the user identity.

That means even if the classifier guesses badly, the retrieval filter still remains inside the user scope.

### Sensitive keyword guard

The project also uses a simple keyword guard for topics that are obviously sensitive.

The keyword catalog is defined in [terraform/locals.tf](terraform/locals.tf) inside `sensitive_keywords`.

Examples:

- HR includes terms such as `performance feedback` and `salary band`
- IT includes terms such as `vpn credential` and `admin access`
- Engineering includes terms such as `source code` and `api key`
- Finance includes terms such as `invoice approval` and `budget owner`

If a user without access to a department asks a question with one of those keywords, the backend returns `restricted`.

### What `restricted` means

`restricted` means the system believes the user is asking for content outside their allowed scope.

It does not search unauthorized data and then refuse to show it. It refuses before that point.

### What `unavailable` means

`unavailable` means the system stayed inside the allowed scope but still could not find strong enough evidence.

That is very different from `restricted`.

Think of it like this:

- `restricted` = you should not see this
- `unavailable` = I looked where you are allowed to look, but I did not find enough

## Knowledge Base and Retrieval Design

This is the AI and knowledge side of the project.

### The knowledge pipeline diagram

```mermaid
flowchart LR
    LOCAL[Local seed-data folder] --> UPLOAD[Terraform uploads files to S3]
    UPLOAD --> DOCS[S3 documents bucket]
    DOCS --> DS[Bedrock data source]
    DS --> PARSE[Bedrock parsing and chunking]
    PARSE --> EMBED[Embedding model]
    EMBED --> INDEX[S3 Vectors index]
    USERQ[User question] --> RETRIEVE[Bedrock Retrieve]
    RETRIEVE --> INDEX
    RETRIEVE --> PASSAGES[Relevant passages]
    PASSAGES --> PROMPT[Prompt builder]
    PROMPT --> ANSWER[Bedrock Runtime Converse]
```

### Where this is defined

- S3 documents bucket: [terraform/data.tf](terraform/data.tf)
- Knowledge Base: [terraform/data.tf](terraform/data.tf)
- S3 Vectors bucket and index: [terraform/data.tf](terraform/data.tf)
- prompt builder: [lambda/shared/rag.py](lambda/shared/rag.py)
- retrieval and answer orchestration: [lambda/chat_handler/app.py](lambda/chat_handler/app.py)

### Source documents

The raw documents are stored in S3.

They are generated locally into `seed-data/` using [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1).

Each document has a matching sidecar metadata file.

Example:

```text
seed-data/engineering/01-deployment-guardrails.md
seed-data/engineering/01-deployment-guardrails.md.metadata.json
```

### Metadata sidecar structure

The sidecar JSON is shaped like this:

```json
{
  "metadataAttributes": {
    "department": "engineering",
    "doc_type": "runbook",
    "audience": "engineering"
  }
}
```

These fields are the main filterable metadata used by the backend.

### Why these metadata fields matter

#### `department`

This is the most important field.

It is the field used to enforce department-level retrieval scope.

#### `doc_type`

This helps the backend narrow retrieval when the question sounds like it is asking for a certain style of document.

Examples:

- runbook
- policy
- faq
- report
- catalog
- template
- workflow

The hint catalog for these is stored in [terraform/locals.tf](terraform/locals.tf) under `doc_type_hints`.

#### `audience`

This helps the backend narrow retrieval by intended reader.

Examples:

- all-employees
- engineering
- finance-approvers
- it-support
- managers

The hint catalog for these is stored in [terraform/locals.tf](terraform/locals.tf) under `audience_hints`.

### How classification works

The classifier in [lambda/chat_handler/app.py](lambda/chat_handler/app.py) is intentionally simple.

It is not an ML classifier. It is a keyword-based classifier.

That is good for a POC because it is easy to read and easy to debug.

The function `classify_question` tries to infer:

- possible department
- possible document type
- possible audience
- confidence
- routing mode

It looks at the hint catalogs defined in [terraform/locals.tf](terraform/locals.tf):

- `department_hints`
- `doc_type_hints`
- `audience_hints`

### Retrieval strategy

The backend uses a two-stage retrieval strategy.

#### Stage 1: narrow retrieval

The backend first tries a focused filter:

- always include allowed departments
- optionally include inferred `doc_type`
- optionally include inferred `audience`

This is built in `build_retrieval_filter` in [lambda/chat_handler/app.py](lambda/chat_handler/app.py).

#### Stage 2: fallback retrieval

If stage 1 does not produce enough strong results, the backend falls back to a broader search:

- keep the department filter
- drop softer metadata filters

This logic lives in `select_passages` in [lambda/chat_handler/app.py](lambda/chat_handler/app.py).

### Relevance threshold

The backend does not trust every retrieval result equally.

It filters out weak results using a minimum similarity score.

That threshold is controlled by `min_relevance_score` in [terraform/variables.tf](terraform/variables.tf).

Default value:

```hcl
min_relevance_score = 0.28
```

### How the final prompt is built

The backend does not pass raw user text directly to the model and hope for the best.

Instead, it builds a structured prompt.

That happens in `build_generation_prompt` in [lambda/shared/rag.py](lambda/shared/rag.py).

The prompt contains:

- the authorized department scope
- the user question
- a numbered list of retrieved passages
- title, department, source, document type, audience, and content for each passage
- instructions to cite sources like `[1]`
- instructions to say it could not find accessible information if evidence is missing

### Why citations work

Each passage is numbered in the prompt.

Example:

```text
[1] Title: Engineering deployment runbook
Department: Engineering
Source: s3://...
Document type: runbook
Audience: engineering
Content:
...
```

The system prompt tells the model to cite these numbers inline.

That is why the answer can say things like `[1]` or `[2]`.

### How answer generation works

After retrieval, the backend calls the Bedrock Converse API.

That code is in `generate_answer` in [lambda/chat_handler/app.py](lambda/chat_handler/app.py).

Default generation settings:

- model: `amazon.nova-lite-v1:0`
- max tokens: `500`
- temperature: `0.1`

The low temperature is intentional. It keeps answers more stable and less creative, which is usually what you want for internal factual answers.

### Health and readiness

The knowledge base can take time to ingest documents after deployment.

That is why this project has a `/health` endpoint.

The health endpoint:

- lists ingestion jobs
- checks the latest one
- returns whether the knowledge base is truly ready
- includes failure reasons when available

This logic lives in `health_payload` in [lambda/chat_handler/app.py](lambda/chat_handler/app.py).

### Knowledge base readiness diagram

```mermaid
flowchart TD
    A[Frontend or operator calls GET /health] --> B[List latest ingestion job]
    B --> C{Any job exists?}
    C -- No --> P[Return PENDING]
    C -- Yes --> D{Status COMPLETE?}
    D -- Yes --> E{Failed document count is zero?}
    E -- Yes --> R[Return ready true]
    E -- No --> F[Return ready false with failure reasons]
    D -- No --> G{Status FAILED?}
    G -- Yes --> H[Return failure reasons]
    G -- No --> I[Return in progress]
```

### Very important implementation detail about S3 Vectors metadata

The S3 Vectors index configuration in [terraform/data.tf](terraform/data.tf) marks these keys as non-filterable:

- `AMAZON_BEDROCK_METADATA`
- `AMAZON_BEDROCK_TEXT`

That is an important implementation detail for stable ingestion.

You should not casually remove it unless you understand the effect on Knowledge Base ingestion behavior.

## Frontend Deep Dive

The frontend is simple by design.

That is good for interns because it makes the control flow easy to follow.

### Frontend pages

| File | Purpose |
| --- | --- |
| [frontend/index.html](frontend/index.html) | landing page with sign-in entry point and health pill |
| [frontend/signup.html](frontend/signup.html) | creates a new user account |
| [frontend/confirm.html](frontend/confirm.html) | confirms the email verification code |
| [frontend/callback.html](frontend/callback.html) | receives the Cognito auth code and exchanges it for tokens |
| [frontend/chat.html](frontend/chat.html) | main app page for chatting |
| [frontend/app.js](frontend/app.js) | all client-side behavior |
| [frontend/styles.css](frontend/styles.css) | all styling |
| [frontend/config.js.tpl](frontend/config.js.tpl) | template used by Terraform to inject live environment settings |

### Runtime config

Terraform renders [frontend/config.js.tpl](frontend/config.js.tpl) into a real `config.js` file and uploads it to the frontend bucket.

That config contains values such as:

- API base URL
- Cognito domain
- user pool ID
- app client ID
- callback URL
- logout URL
- department labels

This design avoids hard-coding live infrastructure values in the repository.

### How the frontend is served

The infrastructure for the frontend lives in [terraform/frontend.tf](terraform/frontend.tf).

Important details:

- files are stored in an S3 bucket
- CloudFront sits in front of the bucket
- CloudFront uses Origin Access Control
- the S3 bucket is not meant for public website hosting
- CloudFront is the public entry point
- static files use `cache_control = "no-store"`
- CloudFront default TTL is zero

That last point makes updates easier to see quickly in a POC.

### How the frontend checks health

The home page calls `/health` so even a signed-out user can see whether the knowledge base is ready.

That logic is in `refreshHealth` in [frontend/app.js](frontend/app.js).

The chat page also calls `/health` through `refreshKnowledgeStatus` so the user sees whether retrieval is ready.

### How the chat UI behaves

The chat page flow in [frontend/app.js](frontend/app.js) does this:

1. load saved session
2. redirect to home if no session exists
3. display the user email
4. display authorized department pills
5. fetch knowledge base health
6. show a welcome message
7. submit the question to `/chat`
8. render answer, citations, and status pills

### Streaming behavior

The UI gives a streaming-like feeling, but it is not true server streaming.

Instead, the frontend receives the full answer and reveals it progressively in `streamMessage` in [frontend/app.js](frontend/app.js).

This is good to know if you plan to add true streaming later.

### Rich answer formatting

The frontend can format assistant text into:

- paragraphs
- bullet lists
- numbered lists
- headings
- code blocks
- inline code
- bold and italic text

That logic lives in these functions in [frontend/app.js](frontend/app.js):

- `setMessageContent`
- `formatAssistantText`
- `renderRichBlock`
- `formatInlineText`

### Citation cards

The backend returns citation objects with:

- title
- source
- similarity score
- document type

The frontend renders these into small cards using `renderCitations` in [frontend/app.js](frontend/app.js).

## Backend Deep Dive

The backend is small, but it carries most of the logic that makes the project interesting.

### Main backend files

| File | Purpose |
| --- | --- |
| [lambda/chat_handler/app.py](lambda/chat_handler/app.py) | main request handler, routing, retrieval, generation, health |
| [lambda/shared/rag.py](lambda/shared/rag.py) | prompt builder and retrieval result extraction helpers |
| [lambda/post_confirmation/app.py](lambda/post_confirmation/app.py) | Cognito post-confirmation group assignment |

### Chat handler structure

The main handler is `handler` in [lambda/chat_handler/app.py](lambda/chat_handler/app.py).

At a high level, it does this:

1. check route
2. serve `/health` or `/chat`
3. validate input question
4. read JWT claims
5. compute allowed departments
6. classify the question
7. block restricted requests early
8. retrieve passages from Bedrock Knowledge Base
9. generate the final answer using Bedrock Runtime
10. return answer and citations

### Main helper functions in the chat handler

| Function | What it does |
| --- | --- |
| `response` | builds a JSON HTTP response with CORS headers |
| `normalize_groups` | turns group claims into a clean lowercase list |
| `extract_allowed_departments` | merges Cognito groups and requested departments into the allowed scope |
| `keyword_restricted_department` | checks for obviously sensitive keywords outside the user scope |
| `match_terms` | keyword matching helper used by the classifier |
| `classify_question` | infers department, doc type, audience, confidence, and routing mode |
| `build_department_filter` | creates the metadata filter for allowed departments |
| `build_retrieval_filter` | adds optional doc type and audience filters |
| `normalize_passages` | converts Bedrock retrieval results into a clean internal structure |
| `retrieve_passages` | calls the Bedrock Knowledge Base Retrieve API |
| `select_passages` | tries primary retrieval, then fallback retrieval |
| `generate_answer` | calls Bedrock Runtime Converse with a prompt built from passages |
| `restricted_payload` | standard response for blocked requests |
| `unavailable_payload` | standard response when authorized evidence is missing |
| `health_payload` | reports ingestion readiness and failure reasons |
| `greeting_payload` | returns a helpful greeting when the user just says hello |

### Shared RAG helper file

[lambda/shared/rag.py](lambda/shared/rag.py) is a small but important file.

It does three jobs:

1. `extract_retrieval_text`
   reads text from retrieval results even if the content structure varies
2. `extract_source_uri`
   figures out where the retrieved chunk came from
3. `build_generation_prompt`
   builds the final evidence-based prompt given to Bedrock Runtime

### Why `extract_retrieval_text` is interesting

Even though our current demo mostly uses text documents, the helper can already read several content forms:

- plain text
- audio transcription
- video summary
- row-based content

That makes the helper more flexible than the current dataset.

### Post-confirmation Lambda

[lambda/post_confirmation/app.py](lambda/post_confirmation/app.py) is short, but important.

It makes the sign-up flow feel automatic.

What it does:

1. receive Cognito post-confirmation event
2. read `custom:requested_depts`
3. keep only known departments
4. call `AdminAddUserToGroup` for each department
5. return the event

Without this function, new users would confirm their email but not automatically get the right group memberships.

### Backend environment variables

The chat Lambda environment is assembled in [terraform/locals.tf](terraform/locals.tf) as `chat_lambda_environment`.

These values are important:

| Variable | Purpose |
| --- | --- |
| `DEPARTMENTS` | full list of valid departments |
| `DEPARTMENT_LABELS` | friendly labels like `Engineering` and `Finance` |
| `DEPARTMENT_HINTS` | keyword hints for department inference |
| `DOC_TYPE_HINTS` | keyword hints for document type inference |
| `AUDIENCE_HINTS` | keyword hints for audience inference |
| `SENSITIVE_KEYWORDS` | department-specific keywords used for restricted requests |
| `KNOWLEDGE_BASE_ID` | the Bedrock Knowledge Base ID |
| `KNOWLEDGE_BASE_DATA_SOURCE_ID` | the Bedrock data source ID |
| `KNOWLEDGE_BASE_RESULT_COUNT` | primary retrieval result count |
| `KNOWLEDGE_BASE_FALLBACK_RESULT_COUNT` | fallback retrieval result count |
| `MIN_RELEVANCE_SCORE` | minimum similarity threshold before generation is allowed |
| `GENERATION_MODEL_ID` | Bedrock model ID for final answer generation |
| `RESPONSE_MAX_TOKENS` | answer size cap |
| `RESTRICTED_MESSAGE` | default user-facing restricted message |
| `SAFE_UNAVAILABLE_MESSAGE` | default user-facing unavailable message |

## Terraform Deep Dive

Terraform is the skeleton of this project.

If the application code is the brain, Terraform is the body.

### Provider setup

[terraform/versions.tf](terraform/versions.tf) defines:

- Terraform version `>= 1.6.0`
- AWS provider `~> 6.40`
- Archive provider `~> 2.5`
- Random provider `~> 3.6`

The AWS provider reads:

- `aws_profile`
- `aws_region`
- `aws_shared_credentials_file`

### Naming and tags

[terraform/main.tf](terraform/main.tf) creates a random suffix.

[terraform/locals.tf](terraform/locals.tf) uses that suffix to build unique names such as:

- frontend bucket name
- documents bucket name
- vector bucket name
- knowledge base name
- vector index name

This helps avoid naming collisions in AWS.

### Terraform file-by-file explanation

#### [terraform/variables.tf](terraform/variables.tf)

This file contains the main input knobs for the project.

Key variables:

| Variable | Default | Meaning |
| --- | --- | --- |
| `aws_region` | `us-east-1` | region where the stack is deployed |
| `aws_profile` | `null` | optional AWS named profile |
| `aws_shared_credentials_file` | `null` | optional custom credentials file path |
| `project_name` | `bedrock-rbac-chatbot` | base name used in resource naming |
| `environment` | `poc` | environment label |
| `departments` | `hr, engineering, it, finance` | valid department list |
| `generation_model_id` | `amazon.nova-lite-v1:0` | answer generation model |
| `embedding_model_id` | `amazon.titan-embed-text-v2:0` | embedding model for KB ingestion |
| `embedding_dimensions` | `256` | vector dimension |
| `knowledge_base_result_count` | `6` | primary retrieval result count |
| `knowledge_base_fallback_result_count` | `10` | fallback retrieval result count |
| `min_relevance_score` | `0.28` | minimum similarity score |
| `response_max_tokens` | `500` | answer length cap |
| `frontend_price_class` | `PriceClass_100` | CloudFront price class |
| `log_retention_days` | `14` | CloudWatch retention |
| `restricted_message` | fixed text | returned for restricted requests |
| `safe_unavailable_message` | fixed text | returned when evidence is missing |

#### [terraform/locals.tf](terraform/locals.tf)

This file is one of the most important Terraform files.

It contains:

- resource naming rules
- department labels
- keyword hints for classification
- sensitive keyword catalogs
- content type mappings for uploads
- frontend runtime config template values
- Lambda environment variable maps

If you want to change how questions are routed or how departments are labeled in the UI, this file is often the first place to look.

#### [terraform/cognito.tf](terraform/cognito.tf)

This file creates the authentication layer.

It defines:

- Cognito user pool
- custom attribute `requested_depts`
- password policy
- app client
- hosted UI domain
- department groups

Notable settings:

- email is the username
- email is auto-verified
- access and ID tokens last 60 minutes
- refresh tokens last 30 days
- token revocation is enabled
- the custom attribute `custom:requested_depts` is readable and writable by the app client

#### [terraform/api.tf](terraform/api.tf)

This file creates the public HTTP API.

Routes:

- `POST /chat`
- `GET /health`

Important design choices:

- `/chat` requires JWT authorization
- `/health` is public
- CORS allows `Authorization` and `Content-Type`
- CORS origin is `*` because this is a POC

#### [terraform/iam.tf](terraform/iam.tf)

This file creates three IAM roles:

1. chat Lambda role
2. post-confirmation Lambda role
3. Knowledge Base service role

Important permissions:

- chat Lambda can call Bedrock retrieve and Bedrock converse APIs
- chat Lambda can list and inspect ingestion jobs
- post-confirmation Lambda can add users to Cognito groups
- Knowledge Base role can read S3 documents, invoke the embedding model, and use S3 Vectors

#### [terraform/lambda.tf](terraform/lambda.tf)

This file packages the entire [lambda](lambda) folder into one zip file using the Archive provider.

Then it creates two Lambda functions that both point into that shared zip:

- chat function
- post-confirmation function

Important runtime settings:

- Python 3.12
- chat Lambda timeout: 30 seconds
- chat Lambda memory: 512 MB
- post-confirmation timeout: 30 seconds
- post-confirmation memory: 256 MB

#### [terraform/data.tf](terraform/data.tf)

This file creates the knowledge layer.

It defines:

- the S3 documents bucket
- server-side encryption for documents
- S3 public access block for documents
- the S3 Vectors bucket
- the S3 Vectors index
- upload of every local file in `seed-data/`
- the Bedrock Knowledge Base
- the Bedrock S3 data source

One especially important line of thinking here is this:

Terraform does not just create empty cloud resources. It also uploads the actual seed documents because of the `aws_s3_object.seed_documents` resource over `fileset("../seed-data", "**/*")`.

That means deployment depends on local data being present.

#### [terraform/frontend.tf](terraform/frontend.tf)

This file creates:

- frontend S3 bucket
- encryption
- access block
- CloudFront Origin Access Control
- CloudFront distribution
- S3 bucket policy allowing CloudFront reads
- upload of static frontend assets
- upload of generated `config.js`

#### [terraform/outputs.tf](terraform/outputs.tf)

This file exports the most useful values after deployment.

Outputs include:

- website URL
- API base URL
- health URL
- Cognito user pool ID
- Cognito app client ID
- Cognito hosted UI base URL
- documents bucket name
- knowledge base ID and ARN
- data source ID
- S3 Vectors bucket name
- S3 Vectors index ARN

### Output table

| Output | Why you care |
| --- | --- |
| `website_url` | open this in your browser to use the app |
| `api_base_url` | useful for manual API testing |
| `health_url` | check whether ingestion is ready |
| `cognito_user_pool_id` | useful for Cognito inspection or AWS Console debugging |
| `cognito_user_pool_client_id` | useful for auth debugging |
| `cognito_hosted_ui_base` | useful to inspect the Hosted UI setup |
| `documents_bucket_name` | useful to inspect uploaded seed files |
| `knowledge_base_id` | useful for Bedrock console and API checks |
| `knowledge_base_data_source_id` | useful for ingestion job checks |
| `s3_vectors_bucket_name` | useful to inspect the vector storage layer |
| `s3_vectors_index_arn` | useful for infrastructure and permission debugging |

## Synthetic Data Deep Dive

The project does not ship with committed seed documents.

Instead, it generates them locally from [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1).

That script is worth reading because it shows how the demo corpus is made.

### Why generate synthetic data?

Because this is a demo project.

We want:

- realistic-looking documents
- multiple formats
- department separation
- repeatable generation
- no real private company data

### What the generator creates

The generator creates documents for:

- Engineering
- HR
- IT
- Finance

It mixes formats such as:

- Markdown
- text
- CSV
- JSON
- HTML

Each document gets a sidecar metadata file.

### Deterministic generation

The script uses stable seeded randomness based on values such as:

- variant
- department
- topic title
- document type
- format

That means the same variant produces the same dataset shape.

This is useful because:

- you can recreate the corpus
- different teammates can generate similar data
- the repo stays clean

### What the script models

The script builds synthetic business context like:

- team names
- partner teams
- systems
- workstreams
- locations
- artifacts
- metrics
- people names
- review dates
- workflow IDs

It then turns that context into documents such as:

- runbooks
- policies
- FAQs
- reports
- catalogs
- templates
- workflows

### Example local command

Run from the repository root:

```powershell
.\scripts\generate-seed-data.ps1 -Variant "rich-v1"
```

### Example generated folder shape

```text
seed-data/
  engineering/
    engineering-runbook-01.md
    engineering-runbook-01.md.metadata.json
    engineering-report-02.csv
    engineering-report-02.csv.metadata.json
  hr/
    hr-policy-01.html
    hr-policy-01.html.metadata.json
  it/
    it-faq-01.txt
    it-faq-01.txt.metadata.json
  finance/
    finance-workflow-01.json
    finance-workflow-01.json.metadata.json
```

### Why `seed-data/` is ignored by Git

This is by design.

The repository stores the generator script, not the generated corpus.

That keeps version control cleaner and avoids committing a large pile of synthetic files that can always be recreated.

### Important note for deployment

If `seed-data/` does not exist, Terraform cannot upload the documents.

So on a fresh clone, the first thing you must do before `terraform apply` is generate the seed data.

## Deployment Guide

This section shows how to deploy the project from scratch.

### Prerequisites

You need:

1. Terraform 1.6 or newer
2. an AWS account
3. AWS credentials with enough permissions
4. Bedrock model access enabled for the models used in this stack
5. a region that supports the required Bedrock and S3 Vectors resources

### Required model access

By default, the stack expects access to:

- `amazon.nova-lite-v1:0`
- `amazon.titan-embed-text-v2:0`

These defaults come from [terraform/variables.tf](terraform/variables.tf).

### AWS credential options

The project supports normal AWS provider authentication through Terraform.

The easiest local workflow is an AWS named profile.

Example AWS credentials file:

```ini
[bedrock-poc-deployer]
aws_access_key_id = YOUR_ACCESS_KEY_ID
aws_secret_access_key = YOUR_SECRET_ACCESS_KEY
```

Example AWS config file:

```ini
[profile bedrock-poc-deployer]
region = us-east-1
output = json
```

Example `terraform.tfvars`:

```hcl
aws_profile = "bedrock-poc-deployer"
aws_region  = "us-east-1"
```

Example with a custom credentials file path:

```hcl
aws_profile                 = "bedrock-poc-deployer"
aws_shared_credentials_file = "C:/Users/your-user/.aws/credentials"
aws_region                  = "us-east-1"
```

### Deployment permissions

The Terraform deployer needs permission to create and update resources across services including:

- IAM
- Lambda
- Cognito
- API Gateway
- S3
- CloudFront
- Bedrock
- S3 Vectors
- CloudWatch Logs

A starter policy is included at [iam/terraform-deployer-policy.json](iam/terraform-deployer-policy.json).

### Full deployment steps

From the repository root:

```powershell
.\scripts\generate-seed-data.ps1 -Variant "rich-v1"
Set-Location .\terraform
terraform init
terraform plan
terraform apply
```

### What happens during deployment

1. Terraform loads providers.
2. Terraform creates naming suffixes.
3. Terraform builds IAM roles and policies.
4. Terraform creates Cognito resources.
5. Terraform packages and deploys Lambdas.
6. Terraform creates the HTTP API.
7. Terraform creates S3 buckets and uploads documents.
8. Terraform creates the S3 Vectors bucket and index.
9. Terraform creates the Bedrock Knowledge Base.
10. Terraform creates the Bedrock data source.
11. Terraform uploads frontend files.
12. Terraform renders and uploads `config.js`.
13. Terraform prints useful outputs.

### Important note after `terraform apply`

The infrastructure can finish creating before the knowledge base is fully ready for search.

This is normal.

You should check `health_url` after deployment.

### Health check example

Open the `health_url` output in the browser, or call it manually.

Example:

```powershell
Invoke-WebRequest -Uri "https://your-api-id.execute-api.us-east-1.amazonaws.com/health"
```

### Expected ready message

When everything is ready, the payload should say something similar to:

```json
{
  "ready": true,
  "status": "COMPLETE",
  "message": "Knowledge base synced and ready."
}
```

### Destroying the stack

If you want to remove the deployment:

```powershell
Set-Location .\terraform
terraform destroy
```

Important note:

The S3 buckets and S3 Vectors bucket are configured with `force_destroy = true` for this POC. That means Terraform can delete them and their contents during destroy.

## How to Demo the POC

This section is useful if you are showing the project to a manager, teammate, or reviewer.

### Recommended demo flow

1. Deploy the stack.
2. Wait until the health endpoint says the knowledge base is ready.
3. Open `website_url`.
4. Create a new user and select only one department, such as Engineering.
5. Confirm the email.
6. Sign in.
7. Show the department pills in the chat UI.
8. Ask a normal Engineering question.
9. Ask a question that sounds like HR-sensitive material.
10. Show that the answer is restricted.

### Example demo questions

Engineering-focused question:

```text
How do we deploy the customer API?
```

IT-focused question:

```text
How do I troubleshoot VPN access for a new laptop?
```

Finance-focused question:

```text
What is the approval process for an invoice exception?
```

Restricted example for an Engineering-only user:

```text
What is the performance feedback of John Doe?
```

### What to point out during the demo

- the app is simple, but the authorization boundary is real
- the answer includes citations
- restricted and unavailable are different outcomes
- health status is shown in the UI
- the user sees only their authorized departments

## Common Change Scenarios

This section answers the question, "If I need to change something, where do I go?"

### Scenario 1: Add a new department

Files to inspect:

- [terraform/variables.tf](terraform/variables.tf)
- [terraform/locals.tf](terraform/locals.tf)
- [terraform/cognito.tf](terraform/cognito.tf)
- [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1)
- [frontend/signup.html](frontend/signup.html)

High-level steps:

1. add the department name to `departments`
2. add a label in `department_labels`
3. add department hints in `department_hints`
4. add sensitive keywords if needed
5. teach the generator how to create documents for that department
6. update the sign-up UI so users can request that department
7. regenerate `seed-data/`
8. run `terraform apply`

### Scenario 2: Change the answer model

File to inspect:

- [terraform/variables.tf](terraform/variables.tf)

Change `generation_model_id`, then apply Terraform again so the Lambda environment is updated.

### Scenario 3: Change the embedding model or vector dimensions

Files to inspect:

- [terraform/variables.tf](terraform/variables.tf)
- [terraform/data.tf](terraform/data.tf)

Be careful here.

Changing embedding model or dimensions affects the knowledge base storage and ingestion behavior.

### Scenario 4: Change the answer text shown for restricted requests

File to inspect:

- [terraform/variables.tf](terraform/variables.tf)

Change `restricted_message`, then apply Terraform again.

### Scenario 5: Tune retrieval quality

Files to inspect:

- [terraform/variables.tf](terraform/variables.tf)
- [terraform/locals.tf](terraform/locals.tf)
- [lambda/chat_handler/app.py](lambda/chat_handler/app.py)

Typical knobs:

- `knowledge_base_result_count`
- `knowledge_base_fallback_result_count`
- `min_relevance_score`
- department hint catalogs
- doc type hint catalogs
- audience hint catalogs

### Scenario 6: Add more seed documents

File to inspect:

- [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1)

Then regenerate the local corpus:

```powershell
.\scripts\generate-seed-data.ps1 -Variant "rich-v2"
```

Then redeploy:

```powershell
Set-Location .\terraform
terraform apply
```

### Scenario 7: Change the frontend wording or layout

Files to inspect:

- [frontend/index.html](frontend/index.html)
- [frontend/signup.html](frontend/signup.html)
- [frontend/confirm.html](frontend/confirm.html)
- [frontend/callback.html](frontend/callback.html)
- [frontend/chat.html](frontend/chat.html)
- [frontend/app.js](frontend/app.js)
- [frontend/styles.css](frontend/styles.css)

## Troubleshooting Guide

This section covers the most common problems teammates are likely to face.

### Troubleshooting table

| Symptom | Likely cause | Where to look | What to do |
| --- | --- | --- | --- |
| `terraform apply` fails because files are missing | `seed-data/` has not been generated yet | [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1), [terraform/data.tf](terraform/data.tf) | generate the seed data, then retry |
| Frontend loads but chat says knowledge base is not ready | ingestion is still running | `/health`, [lambda/chat_handler/app.py](lambda/chat_handler/app.py) | wait until `/health` reports ready |
| Chat returns `restricted` for every request | user may not have valid department membership | Cognito groups, token claims, [lambda/post_confirmation/app.py](lambda/post_confirmation/app.py) | inspect the user in Cognito, sign out and sign back in |
| Chat returns `unavailable` too often | weak retrieval, narrow metadata filters, or poor seed content | [lambda/chat_handler/app.py](lambda/chat_handler/app.py), [terraform/locals.tf](terraform/locals.tf), [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1) | inspect hint catalogs, retrieval thresholds, and seed docs |
| Sign-in fails after account creation | user may not have completed email confirmation | Cognito user status, [frontend/confirm.html](frontend/confirm.html) | confirm the account first |
| UI shows no departments | token may not contain the expected claims or user groups are missing | [frontend/app.js](frontend/app.js), Cognito user details | sign out, sign in again, inspect user groups |
| Health endpoint says failed | ingestion job failed | `/health`, Bedrock ingestion details | inspect returned failure reasons and data source inputs |
| Frontend changes do not appear | browser cache or not yet applied | [terraform/frontend.tf](terraform/frontend.tf) | redeploy and hard refresh the browser |

### Debugging tips by layer

#### Cognito issues

Check:

- user exists in the user pool
- user is confirmed
- user belongs to the right groups
- the hosted UI callback URL matches the deployed frontend URL

Files to inspect:

- [terraform/cognito.tf](terraform/cognito.tf)
- [lambda/post_confirmation/app.py](lambda/post_confirmation/app.py)
- [frontend/app.js](frontend/app.js)

#### API issues

Check:

- the JWT authorizer is using the right issuer and audience
- the browser is sending the `Authorization` header
- `/chat` is protected and `/health` is public as expected

Files to inspect:

- [terraform/api.tf](terraform/api.tf)
- [frontend/app.js](frontend/app.js)

#### Retrieval issues

Check:

- the knowledge base is ready
- the question falls inside the user department scope
- the metadata sidecars are correct
- the seed documents were uploaded
- the relevance threshold is not too high

Files to inspect:

- [lambda/chat_handler/app.py](lambda/chat_handler/app.py)
- [terraform/data.tf](terraform/data.tf)
- [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1)

#### Generation issues

Check:

- the generation model is available in your account and region
- the prompt is being built from real passages
- the Bedrock Runtime permission exists on the chat Lambda role

Files to inspect:

- [lambda/shared/rag.py](lambda/shared/rag.py)
- [lambda/chat_handler/app.py](lambda/chat_handler/app.py)
- [terraform/iam.tf](terraform/iam.tf)

## POC Limits and Production Gaps

This project is a working POC, not a finished enterprise platform.

That does not make it weak. It simply means some choices were made to keep the system understandable and easy to demo.

### Current POC shortcuts

1. users self-select department access during sign-up
2. the frontend stores tokens in browser storage
3. the router is keyword-based, not a learned classifier
4. the chat is effectively single-turn from a backend reasoning point of view
5. the frontend uses a public health endpoint for convenience
6. the app uses broad CORS for simplicity
7. the frontend does not use a stronger app framework or component system

### What a stronger production version might add

1. identity-driven department assignment from a real source of truth
2. audit logging and request tracing
3. conversation history with stricter privacy rules
4. stronger observability dashboards and alarms
5. more advanced data lifecycle workflows
6. document approval pipelines before ingestion
7. stronger frontend session handling
8. more formal prompt and evaluation testing

## Code Reading Guide

If you are onboarding to the codebase, here is the reading order I recommend.

### Reading path for interns

1. [frontend/chat.html](frontend/chat.html)
   See what the user interface looks like.
2. [frontend/app.js](frontend/app.js)
   Understand the browser flow and API calls.
3. [lambda/chat_handler/app.py](lambda/chat_handler/app.py)
   Understand the backend control flow.
4. [lambda/shared/rag.py](lambda/shared/rag.py)
   See how the prompt is built.
5. [lambda/post_confirmation/app.py](lambda/post_confirmation/app.py)
   Learn how group assignment happens.
6. [terraform/api.tf](terraform/api.tf)
   See how the routes are exposed.
7. [terraform/cognito.tf](terraform/cognito.tf)
   See how authentication is defined.
8. [terraform/data.tf](terraform/data.tf)
   See how the knowledge layer is built.
9. [terraform/locals.tf](terraform/locals.tf)
   See the routing hints and shared config.
10. [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1)
    Understand the demo corpus.

### Best files to study for each topic

| Topic | Best file to start with |
| --- | --- |
| sign-up and sign-in | [frontend/app.js](frontend/app.js) |
| chat request flow | [lambda/chat_handler/app.py](lambda/chat_handler/app.py) |
| prompt building | [lambda/shared/rag.py](lambda/shared/rag.py) |
| deployment | [terraform](terraform) |
| authorization | [lambda/chat_handler/app.py](lambda/chat_handler/app.py), [terraform/cognito.tf](terraform/cognito.tf) |
| frontend hosting | [terraform/frontend.tf](terraform/frontend.tf) |
| knowledge ingestion | [terraform/data.tf](terraform/data.tf) |
| synthetic corpus | [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1) |

## Reference Documents

These official documents are good follow-up reading.

### AWS services used here

- Amazon Bedrock Knowledge Bases: https://docs.aws.amazon.com/bedrock/latest/userguide/knowledge-base.html
- Amazon Bedrock Converse API: https://docs.aws.amazon.com/bedrock/latest/userguide/conversation-inference-call.html
- Amazon Bedrock Retrieve API concepts: https://docs.aws.amazon.com/bedrock/latest/userguide/knowledge-base.html
- Amazon Cognito User Pools: https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-user-pools.html
- Cognito Hosted UI and app clients: https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-userpools-server-contract-reference.html
- AWS Lambda: https://docs.aws.amazon.com/lambda/latest/dg/welcome.html
- Amazon API Gateway HTTP APIs: https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api.html
- Amazon CloudFront: https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html
- Amazon S3: https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html
- AWS Identity and Access Management: https://docs.aws.amazon.com/IAM/latest/UserGuide/introduction.html
- Terraform AWS Provider: https://registry.terraform.io/providers/hashicorp/aws/latest/docs

### Repo-specific support files

- cost notes: [COST_ANALYSIS.md](COST_ANALYSIS.md)
- deployer policy starter: [iam/terraform-deployer-policy.json](iam/terraform-deployer-policy.json)
- seed data generator: [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1)

## Glossary

This is a quick dictionary of project terms.

### API Gateway

AWS service that exposes HTTP endpoints and forwards requests to backend services.

### Audience

A metadata field that describes the intended reader of a document.

### Bedrock Knowledge Base

Managed AWS feature that helps retrieve useful knowledge from documents.

### Chunk

A smaller piece of a document created during parsing and ingestion.

### Cognito group

A group inside Cognito used here to represent department membership.

### Converse API

The Bedrock API used here to generate the final answer from retrieved context.

### Department scope

The set of departments a signed-in user is allowed to search.

### Embedding

Numeric representation of text used for semantic comparison.

### JWT

Signed token that carries identity claims.

### Metadata

Extra fields attached to a document, such as department or document type.

### PKCE

OAuth security technique that protects public clients such as browser apps.

### Prompt

The full instruction text sent to the model.

### RAG

Retrieval-Augmented Generation. Retrieve first, generate second.

### Retrieve API

The Bedrock API used here to fetch relevant knowledge chunks from the Knowledge Base.

### S3 Vectors

The vector storage layer used by the Bedrock Knowledge Base in this project.

### Sidecar metadata file

The `.metadata.json` file that sits next to a source document and describes it.

### Terraform

Infrastructure-as-code tool used to create all AWS resources in this repository.

## Final Notes for the Next Team

If you are inheriting this project, remember these three things:

1. the authorization boundary matters more than clever routing
2. the data model matters more than flashy UI work
3. the best place to start debugging is usually the simplest place in the chain

In practice, that means:

- check the user claims
- check the department filter
- check the knowledge base readiness
- check whether the retrieved passages are good
- only then blame the model

That debugging order will save you a lot of time.
