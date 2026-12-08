const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];

function announce(message) {
  const region = $("[data-live]");
  if (region) region.textContent = message;
}

function setupCompanion() {
  const home = $("[data-home-content]");
  const conversation = $("[data-conversation-state]");
  const thread = $("[data-thread]");
  const input = $("[data-composer-input]");
  const mic = $("[data-mic]");
  const send = $(".composer-send");
  const attachment = $("[data-attachment]");
  let listening = false;

  function openConversation() {
    home.hidden = true;
    conversation.hidden = false;
  }

  function updateInput() {
    const hasMessage = Boolean(input.value.trim() || attachment.files.length);
    mic.hidden = hasMessage;
    send.hidden = !hasMessage;
  }

  function toggleListening() {
    listening = !listening;
    openConversation();
    $(".conversation-orb").classList.toggle("is-listening", listening);
    $(".conversation-state-label").textContent = listening ? "聆听中" : "待机";
    mic.setAttribute("aria-label", listening ? "结束聆听" : "开始聆听");
  }

  $$("[data-orb]").forEach(orb => orb.addEventListener("click", toggleListening));
  mic.addEventListener("click", toggleListening);
  input.addEventListener("input", updateInput);
  $(".composer-add").addEventListener("click", () => attachment.click());
  attachment.addEventListener("change", () => {
    input.placeholder = attachment.files[0]?.name || "和我说说吧";
    updateInput();
  });
  $("[data-composer-form]").addEventListener("submit", event => {
    event.preventDefault();
    const value = [input.value.trim(), attachment.files[0]?.name].filter(Boolean).join(" · ");
    if (!value) return;
    openConversation();
    const message = document.createElement("p");
    message.className = "message user-message";
    message.textContent = value;
    thread.append(message);
    $(".conversation-state-label").textContent = "离线";
    listening = false;
    $(".conversation-orb").classList.remove("is-listening");
    input.value = attachment.value = "";
    input.placeholder = "和我说说吧";
    updateInput();
    message.scrollIntoView({ block: "nearest" });
  });
  $("[data-activity]").addEventListener("click", () => $("#activities").showModal());
  $("[data-open-task]").addEventListener("click", () => {
    $("#activities").close();
    openConversation();
    $("[data-task]").hidden = false;
    $("[data-task] summary").focus();
    $(".conversation-state-label").textContent = "任务已完成";
  });
  $("[data-task-source]").addEventListener("click", () => $("#task-source").showModal());
  updateInput();
}

function setupMusic() {
  const menu = $("#capture-menu");
  const capture = $("[data-new-capture]");
  const favorite = $("[data-favorite]");
  favorite.addEventListener("click", () => {
    const selected = favorite.getAttribute("aria-pressed") === "true";
    favorite.setAttribute("aria-pressed", String(!selected));
    favorite.textContent = selected ? "♡" : "♥";
  });
  $("[data-queue]").addEventListener("click", () => $("#queue").showModal());
  capture.addEventListener("click", () => {
    menu.hidden = !menu.hidden;
    capture.setAttribute("aria-expanded", String(!menu.hidden));
  });
  const record = $("[data-record-art]");
  const playButton = $("[data-play]");
  const playIcon = $("[data-play-icon]");
  let isPlaying = false;

  playButton?.addEventListener("click", () => {
    isPlaying = !isPlaying;
    record?.classList.toggle("is-playing", isPlaying);
    playIcon.innerHTML = isPlaying
      ? '<path d="M8 5v14M16 5v14" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>'
      : '<path d="M8 5v14l10-7L8 5Z" fill="currentColor"/>';
    playButton.setAttribute("aria-label", isPlaying ? "暂停播放" : "开始播放");
    announce(isPlaying ? "正在播放海岸线" : "已暂停海岸线");
  });

  $$("[data-view-tab]").forEach((tab) => {
    tab.addEventListener("click", () => {
      $$('[data-view-tab]').forEach((item) => item.setAttribute("aria-selected", String(item === tab)));
      $$('[data-view-panel]').forEach((panel) => panel.classList.toggle("is-active", panel.dataset.viewPanel === tab.dataset.viewTab));
      announce(`${tab.textContent.trim()}视图已打开`);
    });
  });

  const captureSheet = $("[data-capture-sheet]");
  $$("[data-medium]").forEach(button => button.addEventListener("click", () => {
    menu.hidden = true;
    capture.setAttribute("aria-expanded", "false");
    captureSheet.classList.add("is-open");
    $("[data-capture-title]").textContent = "01:26 · 海岸线";
    $("[data-capture-photo]").hidden = button.dataset.medium !== "照片";
    if (button.dataset.medium === "照片") $("[data-capture-photo]").focus();
    else $("[data-capture-text]").focus();
    if (button.dataset.medium === "语音") $("[data-capture-mode=voice]").click();
    else $("[data-capture-mode=text]").click();
  }));
  $$("[data-marker]").forEach((marker) => {
    marker.addEventListener("click", () => {
      $("[data-capture-title]").textContent = `${marker.dataset.marker} · 海岸线`;
      captureSheet?.classList.add("is-open");
      $("[data-capture-text]")?.focus();
      announce(`已打开${marker.dataset.marker}的捕捉编辑`);
    });
  });

  $("[data-capture-save]")?.addEventListener("click", () => {
    const text = $("[data-capture-text]")?.value.trim();
    if (!text && !$("[data-capture-photo]").files.length) {
      announce("请先写下这一刻想留下的内容");
      $("[data-capture-text]")?.focus();
      return;
    }
    $("[data-capture-status]").textContent = "本地草稿已保存，可稍后继续补充";
    captureSheet.classList.remove("is-open");
    capture.focus();
    announce("当前歌曲的记忆草稿已保存");
  });

  $$("[data-capture-mode]").forEach((button) => {
    button.addEventListener("click", () => {
      if (button.dataset.captureMode === "voice" && isPlaying) playButton.click();
      $$("[data-capture-mode]").forEach((item) => item.setAttribute("aria-pressed", String(item === button)));
      $("[data-capture-status]").textContent = button.dataset.captureMode === "voice" ? "录音入口已准备，点击保存前不会启动麦克风" : "文字输入已准备，音乐继续播放";
      announce(button.dataset.captureMode === "voice" ? "已切换到语音捕捉" : "已切换到文字捕捉");
    });
  });
}

function setupRecord() {
  function renderJournal() {
    const editing = location.hash === "#new";
    $("[data-record-list]").hidden = editing;
    $("[data-record-workspace]").hidden = !editing;
    $(".bottom-nav").hidden = editing;
    const text = sessionStorage.getItem("journalDraft");
    const list = $("[data-journal-list]");
    list.replaceChildren();
    if (text) {
      const draft = document.createElement("a");
      draft.href = "#new";
      draft.textContent = `草稿 · ${text}`;
      list.append(draft);
      $("[data-editor]").value = text;
    } else {
      list.textContent = "还没有记录";
    }
  }
  window.addEventListener("hashchange", renderJournal);
  renderJournal();
  const textMode = $("[data-mode-text]");
  const voiceMode = $("[data-mode-voice]");
  const editor = $("[data-editor]");
  const voice = $("[data-record-control]");
  const recordOrb = $("[data-record-orb]");
  const recordTimer = $("[data-record-timer]");
  let timer;
  let elapsed = 0;

  function switchMode(mode) {
    const isVoice = mode === "voice";
    textMode?.setAttribute("aria-pressed", String(!isVoice));
    voiceMode?.setAttribute("aria-pressed", String(isVoice));
    editor?.toggleAttribute("hidden", isVoice);
    voice?.classList.toggle("is-active", isVoice);
    announce(isVoice ? "已进入录音模式，音乐将保持暂停" : "已进入文字模式");
  }

  textMode?.addEventListener("click", () => switchMode("text"));
  voiceMode?.addEventListener("click", () => switchMode("voice"));

  $("[data-record-start]")?.addEventListener("click", (event) => {
    const active = recordOrb.classList.toggle("is-recording");
    event.currentTarget.textContent = active ? "结束录音" : "开始录音";
    if (active) {
      elapsed = 0;
      timer = window.setInterval(() => {
        elapsed += 1;
        const minutes = String(Math.floor(elapsed / 60)).padStart(2, "0");
        const seconds = String(elapsed % 60).padStart(2, "0");
        recordTimer.textContent = `${minutes}:${seconds}`;
      }, 1000);
      announce("录音已开始，当前目标是这条记录");
    } else {
      window.clearInterval(timer);
      announce("录音已结束，原音暂存为本地草稿");
    }
  });

  $("[data-save-record]")?.addEventListener("click", () => {
    const text = $("[data-editor]")?.value.trim();
    if (!text && !recordOrb.classList.contains("is-recording") && elapsed === 0) {
      announce("请先写下一句话或录制一段原音");
      return;
    }
    if (text) sessionStorage.setItem("journalDraft", text);
    $("[data-saved-banner]")?.classList.add("is-visible");
    announce("记录草稿已保存，本地原音和文字内容仍可继续编辑");
  });
}

function setupNavigation() {
  $$("[data-nav]").forEach((button) => {
    button.addEventListener("click", () => {
      const target = button.dataset.nav;
      if (target) window.location.href = target;
    });
  });
}

setupNavigation();
if (document.body.dataset.page === "companion") setupCompanion();
if (document.body.dataset.page === "music") setupMusic();
if (document.body.dataset.page === "record") setupRecord();

const dateField = $("#life-date");
if (dateField) {
  const now = new Date();
  const today = `${now.getFullYear()}-${String(now.getMonth()+1).padStart(2,"0")}-${String(now.getDate()).padStart(2,"0")}`;
  dateField.value = today;
  dateField.addEventListener("change", () => {
    $(".day-events").hidden = dateField.value !== today;
    $("[data-day-empty]").hidden = dateField.value === today;
  });
}
$("[data-photos]")?.addEventListener("change", event => {
  for (const file of event.target.files) {
    const img = document.createElement("img");
    img.alt = file.name;
    img.src = URL.createObjectURL(file);
    img.onload = () => URL.revokeObjectURL(img.src);
    $("[data-gallery]").append(img);
  }
  $("[data-album-empty]").hidden = Boolean($("[data-gallery]").childElementCount);
});
const origins = ["companion", "life", "my", "record", "index"];
const pageName = location.pathname.split("/").pop().split(".")[0];
if (origins.includes(pageName)) {
  $$("a[href='music.html'], a[href='album.html'], a[href^='record.html']").forEach(link => {
    link.search = `from=${pageName}`;
  });
}
$("[data-back]")?.addEventListener("click", () => {
  const from = new URLSearchParams(location.search).get("from");
  if (pageName === "record" && location.hash && !from) history.back();
  else if (origins.includes(from) && history.length > 1) history.back();
  else location.href = "companion.html";
});
