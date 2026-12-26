# PeerBridge

## Live impact counters

The website's public counters are backed by Supabase. Tutor count reflects tutor records added by the owner; “students helped” counts distinct email addresses from sessions the owner marks completed. Student email addresses remain in a private table and are not exposed through the public stats API. Students provide a Saudi mobile number (`+9665XXXXXXXX`) for tutor contact; it does not affect the counter.

1. For a new Supabase project, run [`supabase/setup.sql`](supabase/setup.sql) in the SQL Editor. For the existing PeerBridge project, run [`supabase/migrations/20261226_persist_tutor_profiles.sql`](supabase/migrations/20261226_persist_tutor_profiles.sql) there to add persistent tutor-list access.
2. In **Authentication → Users**, create the owner's email/password account.
3. Copy that user's UUID and run this in the SQL Editor, replacing the placeholder:

   ```sql
   INSERT INTO public.peerbridge_owners (user_id)
   VALUES ('OWNER_AUTH_USER_UUID');
   ```

4. Publish `index.html` to the website. The Supabase project URL and publishable key are configured in the page; the publishable key is intended for browser use. Never put a Supabase service-role key in the website.
5. Open **Owner Portal** and sign in. Tutor profiles are saved in Supabase and are available across browsers. Newly added and removed tutors update the count immediately. Mark a confirmed session completed to count that student as helped.

Tutor profiles (name, subject, and curriculum) are stored in Supabase and shared between browsers. Tutor PINs and session requests remain in browser-local storage; session requests are not shared between devices. Students submit a request without choosing a time, and the tutor contacts them to arrange one. A student is counted once per owner based on their email address. The phone number is saved with the request for tutor contact.

```
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>PeerBridge — Student-Led Peer Tutoring</title>
  <style>
    :root {
      --purple: #6d28d9;
      --purple-dark: #2e1065;
      --lavender: #f5f3ff;
      --border: #ddd6fe;
      --text: #1e1b4b;
      --muted: #625e7d;
      --white: #fff;
      --green: #0f766e;
      --red: #b91c1c;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      padding: 18px 12px 40px;
      background: var(--lavender);
      color: var(--text);
      font: 16px/1.5 system-ui, -apple-system, "Segoe UI", sans-serif;
    }
    .app { max-width: 720px; margin: auto; }
    header, main, section.card {
      background: var(--white);
      border: 1px solid var(--border);
      border-radius: 18px;
      padding: 18px;
      margin-bottom: 14px;
      box-shadow: 0 5px 16px #2e106510;
    }
    header { display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap; }
    h1, h2, h3, p { margin-top: 0; }
    h1 { font-size: 1.35rem; margin-bottom: 0; }
    h2 { font-size: 1.1rem; margin-bottom: 4px; }
    h3 { font-size: 1rem; margin-bottom: 8px; }
    .muted { color: var(--muted); font-size: .9rem; }
    .tabs, .actions { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; }
    button, .button {
      display: inline-flex; align-items: center; justify-content: center;
      gap: 6px; border: 0; border-radius: 10px; padding: 10px 14px;
      background: var(--purple); color: white; font: inherit; font-weight: 700;
      text-decoration: none; cursor: pointer;
    }
    button:hover, .button:hover { filter: brightness(.92); }
    button.secondary, .button.secondary { background: #ede9fe; color: var(--purple-dark); }
    button.danger { background: #fee2e2; color: var(--red); }
    button.green, .button.green { background: var(--green); color: white; }
    input, select {
      width: 100%; padding: 10px 12px; border: 1px solid #c4b5fd;
      border-radius: 10px; background: white; color: var(--text); font: inherit;
    }
    label { display: block; font-size: .86rem; font-weight: 700; margin: 10px 0 4px; }
    .form-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 10px; }
    .tutor, .session, .slot {
      border: 1px solid var(--border); border-radius: 12px; padding: 12px;
      margin-top: 10px; background: #faf9ff;
    }
    .tutor-head, .session-head { display: flex; justify-content: space-between; gap: 10px; align-items: flex-start; }
    .slot { display: flex; justify-content: space-between; align-items: center; gap: 10px; }
    .hidden { display: none !important; }
    .notice { padding: 10px 12px; border-radius: 10px; background: #f3e8ff; margin: 10px 0; }
    .contact { display: flex; gap: 8px; flex-wrap: wrap; }
    .contact > * { flex: 1; min-width: 190px; }
    @media (max-width: 460px) {
      header { align-items: flex-start; }
      .tabs { width: 100%; }
      .tabs button { flex: 1; }
    }
  </style>
</head>
<body>
  <div class="app">
    <header>
      <h1>Peer<span style="color:#6d28d9">Bridge</span></h1>
      <nav class="tabs" aria-label="Website views">
        <button class="secondary" onclick="showView('student')">Student</button>
        <button class="secondary" onclick="showView('tutor')">Tutor</button>
        <button onclick="showView('owner')">Owner Portal</button>
      </nav>
    </header>

    <main id="studentView">
      <h2>Book a peer tutoring session</h2>
      <p class="muted">Choose a tutor and an available time. No tutors are listed until you add them in the Owner Portal.</p>
      <div class="form-grid">
        <div><label for="studentName">Your name</label><input id="studentName" autocomplete="name" /></div>
        <div><label for="studentEmail">Your email</label><input id="studentEmail" type="email" autocomplete="email" /></div>
      </div>
      <label for="studentTutor">Tutor</label>
      <select id="studentTutor" onchange="renderStudentSlots()"></select>
      <label for="studentTopic">What would you like help with?</label>
      <input id="studentTopic" placeholder="Subject or topic" />
      <h3 style="margin-top:14px">Available times</h3>
      <div id="studentSlots" class="muted">Add tutors and schedule slots in the Owner Portal first.</div>
      <button style="margin-top:12px" onclick="requestSession()">Request session</button>
    </main>

    <main id="tutorView" class="hidden">
      <h2>Tutor Portal</h2>
      <p class="muted">Enter the access code provided by the PeerBridge owner to view your schedule.</p>
      <div id="tutorLogin">
        <label for="tutorCode">Tutor access code</label>
        <input id="tutorCode" type="password" autocomplete="off" placeholder="Enter your code" />
        <button style="margin-top:10px" onclick="loginTutor()">Open my portal</button>
      </div>
      <div id="tutorSchedule" class="hidden"></div>
    </main>

    <main id="ownerView" class="hidden">
      <h2>Owner Control Center</h2>
      <p class="muted">Add tutors, set their individual access codes, manage their availability, and remove tutors when needed.</p>
      <div class="notice">This demo stores its information in this browser only. Do not use tutor codes as passwords for other accounts.</div>

      <h3>Add a tutor</h3>
      <div class="form-grid">
        <div><label for="newTutorName">Tutor name</label><input id="newTutorName" placeholder="Tutor name" /></div>
        <div><label for="newTutorSubject">Subject</label><input id="newTutorSubject" placeholder="e.g., Mathematics" /></div>
        <div><label for="newTutorCode">Tutor access code</label><input id="newTutorCode" placeholder="Set a code for this tutor" /></div>
      </div>
      <button style="margin-top:12px" onclick="addTutor()">Add tutor</button>

      <hr style="border:0;border-top:1px solid var(--border);margin:20px 0" />
      <h3>Tutors and schedules</h3>
      <div id="ownerTutors"></div>

      <hr style="border:0;border-top:1px solid var(--border);margin:20px 0" />
      <h3>Session requests</h3>
      <div id="ownerSessions" class="muted">No session requests yet.</div>
    </main>

    <section class="card">
      <h2>Contact PeerBridge</h2>
      <p class="muted">Message us on WhatsApp or email us.</p>
      <div class="contact">
        <a class="button green" href="https://wa.me/966569777790" target="_blank" rel="noopener noreferrer">WhatsApp</a>
        <a class="button secondary" href="mailto:leen.maimani2000@gmail.com">leen.maimani2000@gmail.com</a>
      </div>
    </section>
  </div>

  <script>
    // A new key ensures the previous demo's sample tutors and students are not loaded.
    const STORAGE_KEY = "peerbridge_clean_workspace_v1";
    let state = loadState();
    let selectedSlot = "";
    let loggedInTutorId = "";

    function loadState() {
      try {
        const saved = JSON.parse(localStorage.getItem(STORAGE_KEY));
        if (saved && Array.isArray(saved.tutors) && Array.isArray(saved.sessions)) return saved;
      } catch (_) {}
      return { tutors: [], sessions: [] };
    }

    function saveState() {
      try {
        localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
      } catch (_) {
        alert("Could not save your changes in this browser.");
      }
    }

    function escapeHTML(value) {
      return String(value ?? "").replace(/[&<>"']/g, ch => ({
        "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
      })[ch]);
    }

    function showView(view) {
      document.getElementById("studentView").classList.toggle("hidden", view !== "student");
      document.getElementById("tutorView").classList.toggle("hidden", view !== "tutor");
      document.getElementById("ownerView").classList.toggle("hidden", view !== "owner");
      render();
    }

    function addTutor() {
      const name = document.getElementById("newTutorName").value.trim();
      const subject = document.getElementById("newTutorSubject").value.trim();
      const accessCode = document.getElementById("newTutorCode").value.trim();

      if (!name || !subject || !accessCode) {
        alert("Please enter the tutor's name, subject, and access code.");
        return;
      }
      if (state.tutors.some(t => t.accessCode === accessCode)) {
        alert("That code is already assigned. Please choose a different code.");
        return;
      }

      state.tutors.push({
        id: crypto.randomUUID ? crypto.randomUUID() : String(Date.now()) + Math.random(),
        name, subject, accessCode, slots: []
      });
      document.getElementById("newTutorName").value = "";
      document.getElementById("newTutorSubject").value = "";
      document.getElementById("newTutorCode").value = "";
      saveState();
      render();
    }

    function removeTutor(tutorId) {
      const tutor = state.tutors.find(t => t.id === tutorId);
      if (!tutor || !confirm(`Remove ${tutor.name} and their schedule?`)) return;
      state.tutors = state.tutors.filter(t => t.id !== tutorId);
      state.sessions = state.sessions.filter(s => s.tutorId !== tutorId);
      if (loggedInTutorId === tutorId) logoutTutor();
      saveState();
      render();
    }

    function addSlot(tutorId) {
      const input = document.getElementById(`slot-${tutorId}`);
      const slot = input.value.trim();
      const tutor = state.tutors.find(t => t.id === tutorId);
      if (!slot || !tutor) return;
      if (!tutor.slots.includes(slot)) tutor.slots.push(slot);
      input.value = "";
      saveState();
      render();
    }

    function removeSlot(tutorId, slot) {
      const tutor = state.tutors.find(t => t.id === tutorId);
      if (!tutor) return;
      tutor.slots = tutor.slots.filter(s => s !== slot);
      saveState();
      render();
    }

    function renderStudentSlots() {
      const tutor = state.tutors.find(t => t.id === document.getElementById("studentTutor").value);
      const container = document.getElementById("studentSlots");
      selectedSlot = "";
      if (!tutor || !tutor.slots.length) {
        container.textContent = "No available times are listed for this tutor.";
        return;
      }
      container.innerHTML = tutor.slots.map((slot, i) =>
        `<label class="slot"><span><input type="radio" name="bookingSlot" value="${i}" style="width:auto" /> ${escapeHTML(slot)}</span></label>`
      ).join("");
    }

    function requestSession() {
      const name = document.getElementById("studentName").value.trim();
      const email = document.getElementById("studentEmail").value.trim();
      const topic = document.getElementById("studentTopic").value.trim();
      const tutor = state.tutors.find(t => t.id === document.getElementById("studentTutor").value);
      const selected = document.querySelector('input[name="bookingSlot"]:checked');

      if (!name || !email || !email.includes("@") || !topic || !tutor || !selected) {
        alert("Please enter your name, a valid email, a topic, and select an available time.");
        return;
      }
      const slot = tutor.slots[Number(selected.value)];
      state.sessions.push({
        id: String(Date.now()), tutorId: tutor.id, studentName: name,
        studentEmail: email, topic, slot, status: "Pending"
      });
      tutor.slots.splice(Number(selected.value), 1);
      document.getElementById("studentTopic").value = "";
      saveState();
      render();
      alert("Your session request has been submitted.");
    }

    function loginTutor() {
      const code = document.getElementById("tutorCode").value.trim();
      const tutor = state.tutors.find(t => t.accessCode === code);
      if (!tutor) {
        alert("That tutor code was not recognized. Please check with the owner.");
        return;
      }
      loggedInTutorId = tutor.id;
      document.getElementById("tutorLogin").classList.add("hidden");
      renderTutorSchedule();
    }

    function logoutTutor() {
      loggedInTutorId = "";
      document.getElementById("tutorCode").value = "";
      document.getElementById("tutorLogin").classList.remove("hidden");
      document.getElementById("tutorSchedule").classList.add("hidden");
    }

    function renderTutorSchedule() {
      const tutor = state.tutors.find(t => t.id === loggedInTutorId);
      const container = document.getElementById("tutorSchedule");
      if (!tutor) {
        logoutTutor();
        return;
      }
      const sessions = state.sessions.filter(s => s.tutorId === tutor.id);
      container.classList.remove("hidden");
      container.innerHTML = `
        <div class="notice">Signed in as <strong>${escapeHTML(tutor.name)}</strong> — ${escapeHTML(tutor.subject)}</div>
        <h3>Your schedule</h3>
        ${tutor.slots.length
          ? tutor.slots.map(slot => `<div class="slot">${escapeHTML(slot)}</div>`).join("")
          : '<p class="muted">No open times are currently scheduled.</p>'}
        <h3 style="margin-top:18px">Session requests</h3>
        ${sessions.length ? sessions.map(s => `
          <div class="session">
            <strong>${escapeHTML(s.studentName)}</strong> — ${escapeHTML(s.status)}
            <div class="muted">${escapeHTML(s.studentEmail)} · ${escapeHTML(s.topic)} · ${escapeHTML(s.slot)}</div>
          </div>`).join("") : '<p class="muted">No session requests yet.</p>'}
        <button class="secondary" style="margin-top:12px" onclick="logoutTutor()">Sign out</button>`;
    }

    function render() {
      const select = document.getElementById("studentTutor");
      const previousTutor = select.value;
      select.innerHTML = state.tutors.length
        ? state.tutors.map(t => `<option value="${escapeHTML(t.id)}">${escapeHTML(t.name)} — ${escapeHTML(t.subject)}</option>`).join("")
        : '<option value="">No tutors available yet</option>';
      if (state.tutors.some(t => t.id === previousTutor)) select.value = previousTutor;
      renderStudentSlots();

      document.getElementById("ownerTutors").innerHTML = state.tutors.length
        ? state.tutors.map(t => `
          <article class="tutor">
            <div class="tutor-head">
              <div><strong>${escapeHTML(t.name)}</strong><div class="muted">${escapeHTML(t.subject)}</div></div>
              <button class="danger" onclick="removeTutor('${escapeHTML(t.id)}')">Remove tutor</button>
            </div>
            <div class="muted" style="margin-top:8px">Tutor code: ${escapeHTML(t.accessCode)}</div>
            <h3 style="margin-top:12px">Schedule</h3>
            ${t.slots.length
              ? t.slots.map(slot => `<div class="slot">${escapeHTML(slot)}<button class="danger" onclick="removeSlot('${escapeHTML(t.id)}', '${escapeHTML(slot).replace(/'/g, "\\'")}')">Remove</button></div>`).join("")
              : '<p class="muted">No times added yet.</p>'}
            <div class="form-grid" style="margin-top:10px">
              <input id="slot-${escapeHTML(t.id)}" placeholder="e.g., Sunday 5:00 PM AST" aria-label="New schedule time" />
              <button onclick="addSlot('${escapeHTML(t.id)}')">Add time</button>
            </div>
          </article>`).join("")
        : '<p class="muted">No tutors yet. Add your first tutor above.</p>';

      document.getElementById("ownerSessions").innerHTML = state.sessions.length
        ? state.sessions.map(s => {
            const tutor = state.tutors.find(t => t.id === s.tutorId);
            return `<div class="session"><strong>${escapeHTML(s.studentName)}</strong> with ${escapeHTML(tutor ? tutor.name : "Tutor")}
              <div class="muted">${escapeHTML(s.studentEmail)} · ${escapeHTML(s.topic)} · ${escapeHTML(s.slot)}</div>
              <div class="actions" style="margin-top:8px">
                <span>${escapeHTML(s.status)}</span>
                ${s.status === "Pending" ? `<button class="green" onclick="setSessionStatus('${escapeHTML(s.id)}','Confirmed')">Confirm</button>` : ""}
                <button class="danger" onclick="deleteSession('${escapeHTML(s.id)}')">Remove</button>
              </div></div>`;
          }).join("")
        : '<p class="muted">No session requests yet.</p>';

      if (loggedInTutorId) renderTutorSchedule();
    }

    function setSessionStatus(id, status) {
      const session = state.sessions.find(s => s.id === id);
      if (session) session.status = status;
      saveState();
      render();
    }

    function deleteSession(id) {
      state.sessions = state.sessions.filter(s => s.id !== id);
      saveState();
      render();
    }

    render();
  </script>
</body>
</html>
```
