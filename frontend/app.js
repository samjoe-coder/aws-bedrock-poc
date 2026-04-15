(function () {
  const storageKeys = {
    auth: "department-chatbot-auth",
    oauthState: "department-chatbot-oauth-state",
    pkceVerifier: "department-chatbot-pkce-verifier",
    pendingEmail: "department-chatbot-pending-email",
    sessionId: "department-chatbot-session-id"
  };

  const config = window.APP_CONFIG;

  document.addEventListener("DOMContentLoaded", () => {
    const page = document.body.dataset.page;
    wireGlobalActions();

    if (page === "home") {
      handleHomePage();
    }
    if (page === "signup") {
      handleSignupPage();
    }
    if (page === "confirm") {
      handleConfirmPage();
    }
    if (page === "callback") {
      handleCallbackPage();
    }
    if (page === "chat") {
      handleChatPage();
    }
  });

  function wireGlobalActions() {
    document.querySelectorAll('[data-action="signin"]').forEach((element) => {
      element.addEventListener("click", async (event) => {
        event.preventDefault();
        await startSignIn();
      });
    });
  }

  function handleHomePage() {
    refreshHealth("health-pill");
  }

  function handleSignupPage() {
    const form = document.getElementById("signup-form");
    const message = document.getElementById("signup-message");

    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      showMessage(message, "Creating account...", false);

      const email = form.email.value.trim();
      const password = form.password.value;
      const passwordConfirm = form.passwordConfirm.value;
      const requestedDepartments = Array.from(document.querySelectorAll('#department-checkboxes input:checked')).map((input) => input.value);

      if (password !== passwordConfirm) {
        showMessage(message, "Passwords do not match.", true);
        return;
      }

      if (!requestedDepartments.length) {
        showMessage(message, "Choose at least one department for the demo account.", true);
        return;
      }

      try {
        await cognitoPublicRequest("SignUp", {
          ClientId: config.userPoolClientId,
          Password: password,
          UserAttributes: [
            { Name: "email", Value: email },
            { Name: "custom:requested_depts", Value: requestedDepartments.join(",") }
          ],
          Username: email
        });
        localStorage.setItem(storageKeys.pendingEmail, email);
        showMessage(message, "Account created. Confirm the verification code we emailed you.", false);
        window.setTimeout(() => {
          window.location.href = "confirm.html?email=" + encodeURIComponent(email);
        }, 900);
      } catch (error) {
        showMessage(message, error.message, true);
      }
    });
  }

  function handleConfirmPage() {
    const form = document.getElementById("confirm-form");
    const message = document.getElementById("confirm-message");
    const emailInput = document.getElementById("confirm-email");
    const queryEmail = new URLSearchParams(window.location.search).get("email");
    emailInput.value = queryEmail || localStorage.getItem(storageKeys.pendingEmail) || "";

    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      showMessage(message, "Confirming account...", false);

      try {
        await cognitoPublicRequest("ConfirmSignUp", {
          ClientId: config.userPoolClientId,
          ConfirmationCode: form.code.value.trim(),
          Username: form.email.value.trim()
        });
        showMessage(message, "Account confirmed. Redirecting to sign-in.", false);
        window.setTimeout(async () => {
          await startSignIn();
        }, 900);
      } catch (error) {
        showMessage(message, error.message, true);
      }
    });
  }

  async function handleCallbackPage() {
    const message = document.getElementById("callback-message");
    const params = new URLSearchParams(window.location.search);
    const code = params.get("code");
    const state = params.get("state");
    const expectedState = sessionStorage.getItem(storageKeys.oauthState);
    const codeVerifier = sessionStorage.getItem(storageKeys.pkceVerifier);

    if (!code || !state || state !== expectedState || !codeVerifier) {
      message.textContent = "Sign-in could not be completed. Start again from the home page.";
      return;
    }

    try {
      const tokenResponse = await fetch(config.cognitoDomain + "/oauth2/token", {
        method: "POST",
        headers: {
          "Content-Type": "application/x-www-form-urlencoded"
        },
        body: new URLSearchParams({
          client_id: config.userPoolClientId,
          code: code,
          code_verifier: codeVerifier,
          grant_type: "authorization_code",
          redirect_uri: config.callbackUrl
        })
      });

      const payload = await tokenResponse.json();
      if (!tokenResponse.ok) {
        throw new Error(payload.error_description || payload.error || "Token exchange failed.");
      }

      const session = {
        accessToken: payload.access_token,
        idToken: payload.id_token,
        refreshToken: payload.refresh_token,
        profile: parseJwt(payload.id_token)
      };
      persistSession(session);
      sessionStorage.removeItem(storageKeys.oauthState);
      sessionStorage.removeItem(storageKeys.pkceVerifier);
      window.location.replace("chat.html");
    } catch (error) {
      message.textContent = error.message;
    }
  }

  async function handleChatPage() {
    const session = getSession();
    if (!session) {
      window.location.replace("index.html");
      return;
    }

    const profile = session.profile || {};
    const email = profile.email || "Authenticated user";
    const departments = normalizeGroups(profile["cognito:groups"] || []);

    document.getElementById("profile-email").textContent = email;
    renderDepartmentPills(departments);
    document.getElementById("logout-button").addEventListener("click", handleLogout);
    document.getElementById("chat-clear").addEventListener("click", () => {
      document.getElementById("chat-log").innerHTML = "";
      setStatusLine([]);
    });

    await refreshKnowledgeStatus();
    appendMessage({
      role: "assistant",
      status: "info",
      title: "Ready",
      text: "Ask a department question. The backend will validate your Cognito groups, filter Bedrock Knowledge Base retrieval to your authorized scope, and answer only from the retrieved material."
    });

    const form = document.getElementById("chat-form");
    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      const question = form.question.value.trim();
      if (!question) {
        return;
      }

      const submit = document.getElementById("chat-submit");
      submit.disabled = true;
      appendMessage({ role: "user", title: "You", text: question });
      form.question.value = "";
      const assistantShell = createMessageShell({
        role: "assistant",
        status: "thinking",
        text: "Thinking...",
        title: "Assistant"
      });

      try {
        const result = await fetch(apiUrl("/chat"), {
          method: "POST",
          headers: {
            "Authorization": "Bearer " + getApiBearerToken(session),
            "Content-Type": "application/json"
          },
          body: JSON.stringify({
            question: question,
            sessionId: getOrCreateSessionId()
          })
        });

        const payload = await parseJsonResponse(result);
        if (!result.ok) {
          setStatusLine(["HTTP " + result.status].concat(buildStatusPills(payload)));
          await streamMessage(assistantShell, {
            citations: payload.citations || [],
            role: "assistant",
            status: payload.status || "error",
            text: payload.answer || payload.message || ("Chat request failed with status " + result.status + "."),
            title: payload.department ? config.departmentLabels[payload.department] + " response" : "Assistant"
          });
          return;
        }

        setStatusLine(buildStatusPills(payload));
        await streamMessage(assistantShell, {
          citations: payload.citations || [],
          role: "assistant",
          status: payload.status,
          text: payload.answer,
          title: payload.department ? config.departmentLabels[payload.department] + " answer" : "Assistant"
        });
      } catch (error) {
        await streamMessage(assistantShell, {
          role: "assistant",
          status: "error",
          text: error.message,
          title: "Error"
        });
      } finally {
        submit.disabled = false;
      }
    });
  }

  async function refreshKnowledgeStatus() {
    const element = document.getElementById("kb-status");
    if (!element) {
      return;
    }

    try {
      const result = await fetch(apiUrl("/health"));
      const payload = await result.json();
      if (payload.ready) {
        const scanned = payload.statistics && payload.statistics.numberOfDocumentsScanned ? payload.statistics.numberOfDocumentsScanned : 0;
        element.textContent = scanned ? "Knowledge base ready. Documents scanned: " + scanned + "." : "Knowledge base ready.";
        return;
      }

      if (payload.status === "FAILED") {
        const reasons = payload.failureReasons && payload.failureReasons.length ? " " + payload.failureReasons.join(" | ") : "";
        element.textContent = "Knowledge base sync failed." + reasons;
        return;
      }

      element.textContent = payload.message || (payload.status ? "Knowledge base status: " + payload.status + "." : "Knowledge base sync in progress.");
    } catch (_error) {
      element.textContent = "Health endpoint unavailable.";
    }
  }

  async function refreshHealth(elementId) {
    const element = document.getElementById(elementId);
    if (!element) {
      return;
    }

    try {
      const result = await fetch(apiUrl("/health"));
      const payload = await result.json();
      if (payload.ready) {
        element.textContent = "Knowledge base ready";
        return;
      }

      if (payload.status === "FAILED") {
        element.textContent = "Knowledge base sync failed";
        return;
      }

      element.textContent = payload.status ? "Knowledge base " + payload.status.toLowerCase() : "Knowledge base syncing";
    } catch (_error) {
      element.textContent = "Health check unavailable";
    }
  }

  async function startSignIn() {
    const state = randomString(32);
    const verifier = randomString(96);
    const challenge = await createCodeChallenge(verifier);
    sessionStorage.setItem(storageKeys.oauthState, state);
    sessionStorage.setItem(storageKeys.pkceVerifier, verifier);

    const authorizeUrl = new URL(config.cognitoDomain + "/oauth2/authorize");
    authorizeUrl.searchParams.set("client_id", config.userPoolClientId);
    authorizeUrl.searchParams.set("code_challenge", challenge);
    authorizeUrl.searchParams.set("code_challenge_method", "S256");
    authorizeUrl.searchParams.set("redirect_uri", config.callbackUrl);
    authorizeUrl.searchParams.set("response_type", "code");
    authorizeUrl.searchParams.set("scope", "openid email profile");
    authorizeUrl.searchParams.set("state", state);
    window.location.assign(authorizeUrl.toString());
  }

  function handleLogout() {
    localStorage.removeItem(storageKeys.auth);
    const logoutUrl = new URL(config.cognitoDomain + "/logout");
    logoutUrl.searchParams.set("client_id", config.userPoolClientId);
    logoutUrl.searchParams.set("logout_uri", config.logoutUrl);
    window.location.assign(logoutUrl.toString());
  }

  async function cognitoPublicRequest(action, payload) {
    const response = await fetch(config.cognitoIdpEndpoint, {
      method: "POST",
      headers: {
        "Content-Type": "application/x-amz-json-1.1",
        "X-Amz-Target": "AWSCognitoIdentityProviderService." + action
      },
      body: JSON.stringify(payload)
    });

    const data = await response.json();
    if (!response.ok) {
      throw new Error(data.message || data.__type || "Request failed.");
    }
    return data;
  }

  async function parseJsonResponse(response) {
    const raw = await response.text();
    if (!raw) {
      return {};
    }

    try {
      return JSON.parse(raw);
    } catch (_error) {
      return { message: raw };
    }
  }

  function apiUrl(path) {
    return config.apiBaseUrl.replace(/\/$/, "") + path;
  }

  function persistSession(session) {
    localStorage.setItem(storageKeys.auth, JSON.stringify(session));
  }

  function getSession() {
    const raw = localStorage.getItem(storageKeys.auth);
    if (!raw) {
      return null;
    }

    try {
      return JSON.parse(raw);
    } catch (_error) {
      localStorage.removeItem(storageKeys.auth);
      return null;
    }
  }

  function getApiBearerToken(session) {
    const profile = session && session.profile ? session.profile : {};
    if (profile["cognito:groups"] || profile["custom:requested_depts"]) {
      return session.idToken;
    }
    return session.accessToken || session.idToken;
  }

  function getOrCreateSessionId() {
    const existing = sessionStorage.getItem(storageKeys.sessionId);
    if (existing) {
      return existing;
    }
    const next = randomString(20);
    sessionStorage.setItem(storageKeys.sessionId, next);
    return next;
  }

  function createMessageShell(entry) {
    const log = document.getElementById("chat-log");
    if (!log) {
      return null;
    }

    const message = document.createElement("section");
    const header = document.createElement("header");
    const title = document.createElement("strong");
    const status = document.createElement("span");
    const content = document.createElement("div");
    const citationList = document.createElement("div");

    message.className = ["message", entry.role, entry.status || ""].filter(Boolean).join(" ");
    title.textContent = entry.title || (entry.role === "user" ? "You" : "Assistant");
    header.appendChild(title);

    status.className = "pill mono";
    status.hidden = !entry.status;
    if (entry.status) {
      status.textContent = entry.status;
      header.appendChild(status);
    }

    content.className = "message-body plain";
    setMessageContent(content, entry, true);
    citationList.className = "citation-list";
    citationList.hidden = true;

    message.appendChild(header);
    message.appendChild(content);
    message.appendChild(citationList);

    log.appendChild(message);
    log.scrollTop = log.scrollHeight;

    return {
      citationList: citationList,
      content: content,
      log: log,
      message: message,
      status: status,
      title: title
    };
  }

  function updateMessageShell(shell, entry) {
    if (!shell) {
      return;
    }

    shell.message.className = ["message", entry.role || "assistant", entry.status || ""].filter(Boolean).join(" ");
    shell.title.textContent = entry.title || (entry.role === "user" ? "You" : "Assistant");
    shell.status.hidden = !entry.status;
    if (entry.status) {
      shell.status.textContent = entry.status;
      if (!shell.status.parentNode) {
        shell.message.querySelector("header").appendChild(shell.status);
      }
    }
  }

  function renderCitations(container, citations) {
    if (!container) {
      return;
    }

    container.innerHTML = "";
    container.hidden = !citations || !citations.length;
    if (!citations || !citations.length) {
      return;
    }

    citations.forEach((citation) => {
      const card = document.createElement("div");
      card.className = "citation";
      card.innerHTML = "<strong>" + escapeHtml(citation.title) + "</strong><div class=\"meta-text mono\">" + escapeHtml(citation.source) + "</div><div class=\"meta-text\">Similarity: " + escapeHtml(String(citation.similarity)) + "</div>";
      container.appendChild(card);
    });
  }

  async function streamMessage(shell, entry) {
    if (!shell) {
      appendMessage(entry);
      return;
    }

    updateMessageShell(shell, entry);
    renderCitations(shell.citationList, []);
    shell.content.classList.add("plain");
    shell.content.textContent = "";
    shell.message.classList.add("streaming");

    const text = entry.text || "";
    const totalFrames = Math.min(90, Math.max(18, Math.ceil(text.length / 18)));
    const chunkSize = Math.max(2, Math.ceil(Math.max(text.length, 1) / totalFrames));

    for (let index = 0; index < text.length; index += chunkSize) {
      shell.content.textContent = text.slice(0, index + chunkSize);
      shell.log.scrollTop = shell.log.scrollHeight;
      await sleep(text.length > 120 ? 10 : 18);
    }

    if (!text) {
      shell.content.textContent = entry.text || "";
    }

    shell.message.classList.remove("streaming");
    setMessageContent(shell.content, entry);
    renderCitations(shell.citationList, entry.citations || []);
    shell.log.scrollTop = shell.log.scrollHeight;
  }

  function appendMessage(entry) {
    const shell = createMessageShell(entry);
    if (!shell) {
      return;
    }

    updateMessageShell(shell, entry);
    setMessageContent(shell.content, entry);
    renderCitations(shell.citationList, entry.citations || []);
  }

  function setMessageContent(element, entry, forcePlain) {
    if (!element) {
      return;
    }

    const text = entry && entry.text ? entry.text : "";
    const plain = Boolean(forcePlain) || !shouldFormatEntry(entry);

    element.classList.toggle("plain", plain);
    if (plain) {
      element.textContent = text;
      return;
    }

    element.innerHTML = formatAssistantText(text);
  }

  function shouldFormatEntry(entry) {
    return Boolean(entry && entry.role === "assistant" && entry.text);
  }

  function formatAssistantText(value) {
    const source = String(value || "").replace(/\r\n/g, "\n");
    if (!source.trim()) {
      return "";
    }

    const codeBlocks = [];
    const withPlaceholders = source.replace(/```([\s\S]*?)```/g, (_match, code) => {
      const token = "@@CODE_BLOCK_" + codeBlocks.length + "@@";
      codeBlocks.push("<pre><code>" + escapeHtml(String(code).trim()) + "</code></pre>");
      return token;
    });

    const blocks = withPlaceholders.split(/\n\s*\n/).map((block) => block.trim()).filter(Boolean);
    const rendered = blocks.map((block) => renderRichBlock(block));
    let html = rendered.join("");

    codeBlocks.forEach((markup, index) => {
      html = html.replace("@@CODE_BLOCK_" + index + "@@", markup);
    });

    return html;
  }

  function renderRichBlock(block) {
    if (block.startsWith("@@CODE_BLOCK_") && block.endsWith("@@")) {
      return block;
    }

    const lines = block.split("\n").map((line) => line.trim()).filter(Boolean);
    if (!lines.length) {
      return "";
    }

    if (lines.every((line) => /^[-*]\s+/.test(line))) {
      return "<ul>" + lines.map((line) => "<li>" + formatInlineText(line.replace(/^[-*]\s+/, "")) + "</li>").join("") + "</ul>";
    }

    if (lines.every((line) => /^\d+\.\s+/.test(line))) {
      return "<ol>" + lines.map((line) => "<li>" + formatInlineText(line.replace(/^\d+\.\s+/, "")) + "</li>").join("") + "</ol>";
    }

    if (lines.length === 1 && /^#{1,3}\s+/.test(lines[0])) {
      const line = lines[0];
      const level = Math.min(3, (line.match(/^#+/) || [""])[0].length + 1);
      return "<h" + level + ">" + formatInlineText(line.replace(/^#{1,3}\s+/, "")) + "</h" + level + ">";
    }

    return "<p>" + lines.map((line) => formatInlineText(line)).join("<br>") + "</p>";
  }

  function formatInlineText(value) {
    let escaped = escapeHtml(value);
    escaped = escaped.replace(/`([^`]+)`/g, "<code>$1</code>");
    escaped = escaped.replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
    escaped = escaped.replace(/(^|\W)_([^_]+)_(?=\W|$)/g, "$1<em>$2</em>");
    return escaped;
  }

  function renderDepartmentPills(departments) {
    const container = document.getElementById("authorized-departments");
    container.innerHTML = "";
    departments.forEach((department) => {
      const pill = document.createElement("span");
      pill.className = "pill mono";
      pill.textContent = config.departmentLabels[department] || department;
      container.appendChild(pill);
    });
  }

  function buildStatusPills(payload) {
    const items = [];
    if (payload.classification && payload.classification.source) {
      items.push("Router: " + payload.classification.source);
    }
    if (payload.classification && typeof payload.classification.confidence === "number") {
      items.push("Confidence: " + Number(payload.classification.confidence || 0).toFixed(2));
    }
    if (payload.classification && payload.classification.routeMode) {
      items.push("Route: " + payload.classification.routeMode);
    }
    if (payload.classification && payload.classification.docType) {
      items.push("Doc type: " + payload.classification.docType);
    }
    if (payload.classification && payload.classification.topicKeywords && payload.classification.topicKeywords.length) {
      items.push("Topic: " + payload.classification.topicKeywords.slice(0, 2).join(", "));
    }
    if (payload.classification && payload.classification.fallbackApplied) {
      items.push("Fallback: broadened");
    }
    if (payload.model) {
      items.push("Model: " + payload.model);
    }
    if (payload.department) {
      items.push("Department: " + (config.departmentLabels[payload.department] || payload.department));
    }
    if (payload.requestedDepartment) {
      items.push("Requested: " + (config.departmentLabels[payload.requestedDepartment] || payload.requestedDepartment));
    }
    if (payload.why) {
      items.push("Reason: " + payload.why);
    }
    return items;
  }

  function setStatusLine(items) {
    const container = document.getElementById("last-status");
    if (!container) {
      return;
    }
    container.innerHTML = "";
    items.forEach((text) => {
      const pill = document.createElement("span");
      pill.className = "pill mono";
      pill.textContent = text;
      container.appendChild(pill);
    });
  }

  function showMessage(element, text, isError) {
    element.style.display = "block";
    element.className = "notice" + (isError ? " warn" : "");
    element.textContent = text;
  }

  function normalizeGroups(raw) {
    if (Array.isArray(raw)) {
      return raw.map((value) => String(value).toLowerCase());
    }
    if (typeof raw === "string") {
      try {
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed)) {
          return parsed.map((value) => String(value).toLowerCase());
        }
      } catch (_error) {
        return raw.split(",").map((value) => value.trim().toLowerCase()).filter(Boolean);
      }
    }
    return [];
  }

  function parseJwt(token) {
    const payload = token.split(".")[1];
    const normalized = payload.replace(/-/g, "+").replace(/_/g, "/");
    const padded = normalized + "=".repeat((4 - (normalized.length % 4)) % 4);
    return JSON.parse(atob(padded));
  }

  function randomString(length) {
    const charset = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
    const values = new Uint8Array(length);
    window.crypto.getRandomValues(values);
    return Array.from(values, (value) => charset[value % charset.length]).join("");
  }

  async function createCodeChallenge(codeVerifier) {
    const buffer = await window.crypto.subtle.digest("SHA-256", new TextEncoder().encode(codeVerifier));
    return base64UrlEncode(buffer);
  }

  function base64UrlEncode(buffer) {
    const bytes = new Uint8Array(buffer);
    let value = "";
    bytes.forEach((byte) => {
      value += String.fromCharCode(byte);
    });
    return btoa(value).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  function sleep(ms) {
    return new Promise((resolve) => {
      window.setTimeout(resolve, ms);
    });
  }

  function escapeHtml(value) {
    return String(value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/\"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }
})();
