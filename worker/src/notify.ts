/** Where notices go. Without an address or a topic, none are sent. */
export interface NotifySettings {
	/** The base address of an ntfy server. */
	NTFY_URL?: string;
	NTFY_TOPIC?: string;
	NTFY_TOKEN?: string;
}

export interface Notice {
	title: string;
	message: string;
	/** From 1 to 5, the most urgent. */
	priority: number;
	/** Names of emoji. */
	tags: string[];
}

/** Whether the server took the notice. Never rejects. */
export async function notify(settings: NotifySettings, notice: Notice): Promise<boolean> {
	const { NTFY_URL, NTFY_TOPIC, NTFY_TOKEN } = settings;
	if (!NTFY_URL || !NTFY_TOPIC) return false;
	try {
		const response = await fetch(NTFY_URL, {
			method: 'POST',
			headers: { ...(NTFY_TOKEN && { Authorization: `Bearer ${NTFY_TOKEN}` }) },
			body: JSON.stringify({ topic: NTFY_TOPIC, ...notice }),
			// Followed, a redirect could carry the token to another host.
			redirect: 'manual',
			signal: AbortSignal.timeout(5000),
		});
		return response.ok;
	} catch {
		return false;
	}
}
