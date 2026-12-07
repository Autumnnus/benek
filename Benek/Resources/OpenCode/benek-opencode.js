// Benek: shows OpenCode permission questions and working status in the Mac notch.
// Installed and kept up to date by Benek (Settings › AI Agents › Coding agents); remove it there to disconnect.
// If Benek is not running, nothing changes: OpenCode asks in its own window as usual.
// benek-plugin-version: 2

import os from "node:os"
import http from "node:http"

const SOCKET = process.env.BENEK_SOCKET || `${os.homedir()}/Library/Application Support/Benek/approvals.sock`
const ASK_TIMEOUT_MS = 145_000
const EVENT_TIMEOUT_MS = 3_000
/** After the last subagent ends, how long to wait for the main session to pick its result up before calling the job done. */
const SETTLE_MS = 8_000

/** POSTs JSON to Benek over its local socket. Resolves with the response text, or "" if Benek is not there. */
function post(path, body, timeoutMs) {
  const data = JSON.stringify(body)
  return new Promise((resolve) => {
    const request = http.request(
      {
        socketPath: SOCKET,
        path,
        method: "POST",
        headers: { "Content-Type": "application/json", "Content-Length": Buffer.byteLength(data) },
      },
      (response) => {
        let text = ""
        response.setEncoding("utf8")
        response.on("data", (chunk) => (text += chunk))
        response.on("end", () => resolve(text))
        response.on("error", () => resolve(""))
      },
    )
    request.setTimeout(timeoutMs, () => {
      request.destroy()
      resolve("")
    })
    request.on("error", () => resolve(""))
    request.end(data)
  })
}

/** OpenCode tool and permission names, in the names Benek already describes ("Wants to run a command" etc.). */
const TOOL_NAMES = {
  shell: "Bash",
  bash: "Bash",
  edit: "Edit",
  patch: "Edit",
  apply_patch: "Edit",
  multiedit: "Edit",
  write: "Write",
  read: "Read",
  grep: "Grep",
  glob: "Glob",
  list: "LS",
  webfetch: "WebFetch",
  websearch: "WebSearch",
  subagent: "Task",
  task: "Task",
  todowrite: "TodoWrite",
}

function toolName(name) {
  return TOOL_NAMES[name] ?? name
}

/** Builds the tool input Benek shows from a permission check: the action and what it applies to. */
function describe(action, resources) {
  const list = Array.isArray(resources) ? resources.map(String) : []
  const tool = toolName(action)
  switch (tool) {
    case "Bash":
      return { tool, input: { command: list.join(" ") } }
    case "Edit":
    case "Write":
    case "Read":
      return { tool, input: { file_path: list[0] ?? "" } }
    case "WebFetch":
      return { tool, input: { url: list[0] ?? "" } }
    case "WebSearch":
      return { tool, input: { query: list[0] ?? "" } }
    case "Task":
      return { tool, input: { subagent_type: list[0] ?? "", description: list.join(", ") } }
    default:
      return { tool, input: list.length ? { path: list.join(" ") } : {} }
  }
}

export default {
  id: "benek",
  async setup(ctx) {
    const directory = ctx.location?.directory ?? process.cwd()
    const parents = new Map() // session ID → parent session ID (null for a main session)
    const busy = new Set() // main sessions currently working
    const children = new Map() // main session ID → its subagent sessions still working
    const settle = new Map() // main session ID → timer that reports the job done once subagents are finished

    function event(name, sessionID, extra = {}) {
      return post("/opencode-event", { hook_event_name: name, session_id: sessionID, cwd: directory, ...extra }, EVENT_TIMEOUT_MS)
    }

    async function parentOf(sessionID) {
      if (parents.has(sessionID)) return parents.get(sessionID)
      try {
        const info = await ctx.session.get({ sessionID })
        parents.set(sessionID, info?.parentID ?? null)
      } catch {
        parents.set(sessionID, null)
      }
      return parents.get(sessionID)
    }

    /** The main session: subagents count as part of the job that started them. */
    async function rootOf(sessionID) {
      let id = sessionID
      for (let depth = 0; depth < 8; depth++) {
        const parent = await parentOf(id)
        if (!parent) return id
        id = parent
      }
      return id
    }

    /** The main session's work is done; with subagents still running, Benek waits for them instead of alerting. */
    function stop(root) {
      clearTimeout(settle.get(root))
      settle.delete(root)
      const running = children.get(root)?.size ?? 0
      const tasks = Array.from({ length: running }, () => ({ type: "subagent", status: "running" }))
      return event("Stop", root, { background_tasks: tasks })
    }

    async function onEvent(type, data) {
      const sessionID = data?.sessionID
      if (!sessionID) return
      switch (type) {
        case "session.created":
          parents.set(sessionID, data.parentID ?? null)
          return
        case "session.execution.started": {
          const root = await rootOf(sessionID)
          if (root !== sessionID) {
            if (!children.has(root)) children.set(root, new Set())
            children.get(root).add(sessionID)
            return
          }
          clearTimeout(settle.get(root))
          settle.delete(root)
          if (!busy.has(root)) {
            busy.add(root)
            await event("UserPromptSubmit", root)
          }
          return
        }
        case "session.execution.succeeded":
        case "session.execution.failed":
        case "session.execution.interrupted": {
          const root = await rootOf(sessionID)
          if (root !== sessionID) {
            const running = children.get(root)
            running?.delete(sessionID)
            // The main session usually wakes up to read the subagent's answer; if it does not, the job is done.
            if (!busy.has(root) && running?.size === 0 && !settle.has(root)) {
              settle.set(root, setTimeout(() => stop(root), SETTLE_MS))
            }
            return
          }
          if (busy.delete(root)) await stop(root)
          return
        }
      }
    }

    const controller = new AbortController()
    ;(async () => {
      try {
        for await (const e of ctx.event.subscribe({ signal: controller.signal })) {
          if (!String(e?.type).startsWith("session.")) continue
          onEvent(e.type, e.data ?? e.properties).catch(() => {})
        }
      } catch {}
    })()

    // OpenCode checks each action against its permission rules; "ask" ones are asked in the notch first.
    await ctx.permission.hook("evaluate", async (check) => {
      if (check.effect !== "ask") return
      const { tool, input } = describe(check.action, check.resources)
      const text = await post(
        "/opencode",
        { hook_event_name: "PermissionRequest", session_id: await rootOf(check.sessionID), cwd: directory, tool_name: tool, tool_input: input },
        ASK_TIMEOUT_MS,
      )
      if (!text) return // no answer in the notch: OpenCode asks in its own window
      let decision
      try {
        decision = JSON.parse(text)?.hookSpecificOutput?.decision
      } catch {}
      if (decision?.behavior === "allow") check.effect = "allow"
      else if (decision?.behavior === "deny") {
        check.effect = "deny"
        check.message = decision.message ?? "The user denied this request in Benek."
      }
    })

    await ctx.tool.hook("execute.after", async (call) => {
      if (!call?.sessionID) return
      const root = await rootOf(call.sessionID)
      await event("PostToolUse", root, { tool_name: toolName(call.tool), tool_input: call.input ?? {} })
    })

    return () => {
      controller.abort()
      for (const timer of settle.values()) clearTimeout(timer)
    }
  },
}
