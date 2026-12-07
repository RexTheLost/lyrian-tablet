// Angel's Table relay: invite codes for online play.
//
// Players can't reach each other's PCs without opening ports, so the GM's game (the host)
// asks this Worker for a short code and everyone connects OUT to the same room. The room
// (one Durable Object per code) passes messages between the host and each player and knows
// nothing about what is in them. It stores nothing but the host's key while the room is open.
//
//   POST /new                          -> {"code": "K7M2QX", "key": "<host key>"}
//   GET  /room/CODE?role=host&key=KEY  -> WebSocket; the host is always peer 1
//   GET  /room/CODE?role=join          -> WebSocket; a player gets the next free peer id
//
// Server -> client control frames (JSON text):
//   {"t":"welcome","id":N}  {"t":"join","id":N}  {"t":"leave","id":N}
//   {"t":"host_gone"}  {"t":"host_back"}  {"t":"closed"}  {"t":"error","m":"..."}
// Messages: a client sends {"to": N, "m": <anything>} (0 = everyone, N = that peer,
// -N = everyone but N); the room delivers {"from": <sender id>, "m": ...}. Players reach
// only the host; the host reaches anyone.
//
// If the host drops, players stay connected for HOST_GRACE_MS and are told "host_gone";
// the host can come back with the same code and key ("host_back"), then resends the table.
//
// Reports (bugs / suggestions sent from inside the app; no account needed):
//   POST /report  {"kind": "bug"|"suggestion", "text", "info": {...}, "test": bool} -> {"ok", "id"}
//   GET  /reports?key=ADMIN_KEY                 -> {"reports": [...]} not yet filed
//   POST /reports/N/filed?key=ADMIN_KEY {"url"} -> marks one filed
//   (tools/fetch_reports.py files them as issues in the private GitHub repo.)
//
// Updates (builds live in KV "BUILDS", split into parts; only the newest per platform is kept):
//   GET  /latest?platform=windows|android|quest|sheetmaker      -> {"version", "notes", "size", "file"} or {}
//   GET  /download?platform=...                -> the build file
//   PUT  /upload?key=&platform=&part=N          (body: the part's bytes)
//   POST /publish?key=&platform=  {"version", "notes", "parts", "size", "file"}
//   (tools/publish.py uploads and publishes.)

import { DurableObject } from "cloudflare:workers";

const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // no I, O, 0 or 1: easy to read out loud
const CODE_LENGTH = 6;
const MAX_PEOPLE = 16;             // the GM + 15 players
const MAX_MESSAGE = 2 << 20;       // 2 MiB: a table snapshot is far smaller
const HOST_GRACE_MS = 5 * 60 * 1000;
const PLATFORMS = ["windows", "android", "quest", "sheetmaker"];   // sheetmaker: Angel's Sheet Maker (Windows)
const MAX_REPORT = 4000;          // characters of the player's own words
const PER_SENDER_HOUR = 6;        // reports one address may send in an hour
const ALL_HOUR = 120;             // reports the inbox takes in an hour, from everyone

async function hash(text) {
	// Only a hash of the sender's address is kept, for the hourly limit.
	const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode("angels-table:" + text));
	return [...new Uint8Array(digest)].slice(0, 12).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function clean(value, limit) {
	return String(value ?? "").replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, "").slice(0, limit);
}

function randomText(n) {
	const bytes = crypto.getRandomValues(new Uint8Array(n));
	let out = "";
	for (const b of bytes) {
		out += ALPHABET[b % ALPHABET.length];
	}
	return out;
}

export default {
	async fetch(request, env) {
		const url = new URL(request.url);
		if (url.pathname === "/") {
			return new Response("Angel's Table relay: POST /new for an invite code, POST /report to send a report.\n");
		}
		if (url.pathname === "/report" && request.method === "POST") {
			let report;
			try {
				report = await request.json();
			} catch (e) {
				return Response.json({ ok: false, error: "That was not a report." }, { status: 400 });
			}
			const sender = await hash(request.headers.get("CF-Connecting-IP") || "unknown");
			const result = await env.REPORTS.getByName("inbox").add(report, sender);
			return Response.json(result, { status: result.ok ? 200 : (result.status || 400) });
		}
		const admin = env.ADMIN_KEY && url.searchParams.get("key") === env.ADMIN_KEY;
		if (url.pathname === "/reports" || url.pathname.startsWith("/reports/")) {
			if (!admin) {
				return new Response("Not found", { status: 404 });
			}
			const inbox = env.REPORTS.getByName("inbox");
			if (url.pathname === "/reports" && request.method === "GET") {
				return Response.json({ reports: await inbox.waiting() });
			}
			const filed = url.pathname.match(/^\/reports\/(\d+)\/filed$/);
			if (filed && request.method === "POST") {
				const body = await request.json().catch(() => ({}));
				return Response.json({ ok: await inbox.markFiled(Number(filed[1]), String(body.url || "")) });
			}
		}
		const platform = url.searchParams.get("platform");
		if (url.pathname === "/latest" && request.method === "GET") {
			if (!PLATFORMS.includes(platform)) {
				return Response.json({});
			}
			const meta = await env.BUILDS.get("latest:" + platform, "json");
			return Response.json(meta ? { version: meta.version, notes: meta.notes, size: meta.size, file: meta.file } : {});
		}
		if (url.pathname === "/download" && request.method === "GET") {
			const meta = PLATFORMS.includes(platform) ? await env.BUILDS.get("latest:" + platform, "json") : null;
			if (!meta) {
				return new Response("No build yet.", { status: 404 });
			}
			const stream = new ReadableStream({
				async start(controller) {
					for (let i = 0; i < meta.parts; i++) {
						const part = await env.BUILDS.get(`build:${platform}:${meta.version}:${i}`, "arrayBuffer");
						if (!part) {
							controller.error(new Error("missing part " + i));
							return;
						}
						controller.enqueue(new Uint8Array(part));
					}
					controller.close();
				},
			});
			return new Response(stream, { headers: {
				"Content-Type": "application/octet-stream", "Content-Length": String(meta.size),
				"Content-Disposition": `attachment; filename="${meta.file}"` } });
		}
		if (url.pathname === "/upload" && request.method === "PUT") {
			const version = url.searchParams.get("version") || "";
			const part = Number(url.searchParams.get("part"));
			if (!admin || !PLATFORMS.includes(platform) || !version || !(part >= 0)) {
				return new Response("Not found", { status: 404 });
			}
			await env.BUILDS.put(`build:${platform}:${version}:${part}`, await request.arrayBuffer());
			return Response.json({ ok: true });
		}
		if (url.pathname === "/publish" && request.method === "POST") {
			if (!admin || !PLATFORMS.includes(platform)) {
				return new Response("Not found", { status: 404 });
			}
			const meta = await request.json();
			const old = await env.BUILDS.get("latest:" + platform, "json");
			await env.BUILDS.put("latest:" + platform, JSON.stringify({ version: String(meta.version),
				notes: String(meta.notes || "").slice(0, 2000), parts: Number(meta.parts), size: Number(meta.size),
				file: String(meta.file) }));
			if (old && old.version !== String(meta.version)) {
				for (let i = 0; i < old.parts; i++) {
					await env.BUILDS.delete(`build:${platform}:${old.version}:${i}`);
				}
			}
			return Response.json({ ok: true });
		}
		if (url.pathname === "/new" && request.method === "POST") {
			for (let attempt = 0; attempt < 6; attempt++) {
				const code = randomText(CODE_LENGTH);
				if (!(await env.ROOMS.getByName(code).isOpen())) {
					return Response.json({ code, key: randomText(16) });
				}
			}
			return new Response("No free room, try again.", { status: 503 });
		}
		const room = url.pathname.match(/^\/room\/([A-Z2-9]{6})$/);
		if (room) {
			if (request.headers.get("Upgrade") !== "websocket") {
				return new Response("Expected Upgrade: websocket", { status: 426 });
			}
			return env.ROOMS.getByName(room[1]).fetch(request);
		}
		return new Response("Not found", { status: 404 });
	},
};

export class Room extends DurableObject {
	// Whether this room is in use (so a new code is never one in use).
	async isOpen() {
		return this.ctx.getWebSockets().length > 0 || (await this.ctx.storage.get("key")) !== undefined;
	}

	async fetch(request) {
		const params = new URL(request.url).searchParams;
		const role = params.get("role") === "host" ? "host" : "join";
		const sockets = this.ctx.getWebSockets();
		const host = sockets.find((ws) => ws.deserializeAttachment()?.id === 1);
		const key = await this.ctx.storage.get("key");
		const [client, server] = Object.values(new WebSocketPair());
		this.ctx.acceptWebSocket(server);

		let refusal = "";
		if (role === "host" && host) {
			refusal = "That room already has a GM connected.";
		} else if (role === "host" && key !== undefined && params.get("key") !== key) {
			refusal = "That room belongs to another GM.";
		} else if (role === "join" && key === undefined) {
			refusal = "No table is open under that code.";
		} else if (role === "join" && sockets.length >= MAX_PEOPLE) {
			refusal = "That table is full.";
		}
		if (refusal !== "") {
			server.send(JSON.stringify({ t: "error", m: refusal }));
			server.close(4001, refusal);
			return new Response(null, { status: 101, webSocket: client });
		}

		let id = 1;
		if (role === "host") {
			if (key === undefined) {
				await this.ctx.storage.put("key", String(params.get("key") || randomText(16)));
			}
			await this.ctx.storage.deleteAlarm();
		} else {
			// Ids are never reused while the room is open.
			id = (await this.ctx.storage.get("next")) ?? 2;
			await this.ctx.storage.put("next", id + 1);
		}
		server.serializeAttachment({ id });
		server.send(JSON.stringify({ t: "welcome", id }));
		if (role === "join" && host) {
			host.send(JSON.stringify({ t: "join", id }));
		}
		if (role === "host") {
			// back after a drop: tell everyone, and tell the host who is still here
			for (const other of sockets) {
				const them = other.deserializeAttachment();
				if (them && them.id !== 1) {
					other.send(JSON.stringify({ t: "host_back" }));
					server.send(JSON.stringify({ t: "join", id: them.id }));
				}
			}
		}
		return new Response(null, { status: 101, webSocket: client });
	}

	async webSocketMessage(ws, message) {
		const me = ws.deserializeAttachment();
		if (!me || typeof message !== "string" || message.length > MAX_MESSAGE) {
			return;
		}
		let packet;
		try {
			packet = JSON.parse(message);
		} catch (e) {
			return;
		}
		const to = Number(packet.to) || 0;
		const out = JSON.stringify({ from: me.id, m: packet.m });
		for (const other of this.ctx.getWebSockets()) {
			const them = other.deserializeAttachment();
			if (!them || them.id === me.id) {
				continue;
			}
			if (me.id !== 1 && them.id !== 1) {
				continue; // players reach only the host
			}
			if (to === 0 || to === them.id || (to < 0 && them.id !== -to)) {
				other.send(out);
			}
		}
	}

	async webSocketClose(ws) {
		await this.left(ws);
	}

	async webSocketError(ws) {
		await this.left(ws);
	}

	async left(ws) {
		const me = ws.deserializeAttachment();
		try {
			ws.close(1000, "bye");
		} catch (e) {
			// already closed
		}
		const others = this.ctx.getWebSockets().filter((other) => other !== ws);
		if (me && me.id === 1) {
			// the GM dropped: players wait a while for them to come back
			for (const other of others) {
				try {
					other.send(JSON.stringify({ t: "host_gone" }));
				} catch (e) {
					// already closed
				}
			}
			await this.ctx.storage.setAlarm(Date.now() + HOST_GRACE_MS);
			return;
		}
		if (me) {
			const host = others.find((other) => other.deserializeAttachment()?.id === 1);
			if (host) {
				host.send(JSON.stringify({ t: "leave", id: me.id }));
			}
		}
		if (others.length === 0) {
			await this.ctx.storage.setAlarm(Date.now() + HOST_GRACE_MS);
		}
	}

	// The GM didn't come back (or everyone left): close the room for good.
	async alarm() {
		const host = this.ctx.getWebSockets().find((ws) => ws.deserializeAttachment()?.id === 1);
		if (host) {
			return;
		}
		for (const other of this.ctx.getWebSockets()) {
			try {
				other.send(JSON.stringify({ t: "closed" }));
				other.close(4000, "The GM left.");
			} catch (e) {
				// already closed
			}
		}
		await this.ctx.storage.deleteAll();
	}
}


// The inbox for reports sent from the app.
export class Reports extends DurableObject {
	constructor(ctx, env) {
		super(ctx, env);
		ctx.blockConcurrencyWhile(async () => {
			this.ctx.storage.sql.exec(`CREATE TABLE IF NOT EXISTS reports (
				id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, kind TEXT NOT NULL,
				text TEXT NOT NULL, info TEXT NOT NULL, sender TEXT NOT NULL, test INTEGER NOT NULL,
				issue TEXT NOT NULL DEFAULT '')`);
		});
	}

	async add(report, sender) {
		const kind = report && report.kind === "suggestion" ? "suggestion" : "bug";
		const text = clean(report && report.text, MAX_REPORT).trim();
		if (text.length < 3) {
			return { ok: false, error: "Write a few words first." };
		}
		const info = JSON.stringify(report && typeof report.info === "object" && report.info ? report.info : {}).slice(0, 4000);
		const test = report && report.test === true ? 1 : 0;
		const hourAgo = Date.now() - 3600 * 1000;
		const mine = this.ctx.storage.sql.exec("SELECT COUNT(*) AS n FROM reports WHERE sender = ? AND at > ?", sender, hourAgo).one().n;
		const all = this.ctx.storage.sql.exec("SELECT COUNT(*) AS n FROM reports WHERE at > ?", hourAgo).one().n;
		if (mine >= PER_SENDER_HOUR || all >= ALL_HOUR) {
			return { ok: false, status: 429, error: "Too many reports in the last hour; please try again later." };
		}
		const id = this.ctx.storage.sql.exec(
			"INSERT INTO reports (at, kind, text, info, sender, test) VALUES (?, ?, ?, ?, ?, ?) RETURNING id",
			Date.now(), kind, text, info, sender, test).one().id;
		return { ok: true, id };
	}

	async waiting() {
		return this.ctx.storage.sql.exec("SELECT id, at, kind, text, info, test FROM reports WHERE issue = '' ORDER BY id").toArray();
	}

	async markFiled(id, url) {
		this.ctx.storage.sql.exec("UPDATE reports SET issue = ? WHERE id = ?", url || "filed", id);
		return true;
	}
}
