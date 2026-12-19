"use strict";

/* YARD integration for the RDoc Aliki theme:
 * same as YARD's default template. */

function hookInheritanceTree() {
	document.querySelectorAll(".inheritanceTree").forEach((toggle) => {
		const container = toggle.parentElement;

		toggle.setAttribute("role", "button");
		toggle.setAttribute("aria-expanded", "false");
		toggle.addEventListener("click", (e) => {
			e.preventDefault();
			const expanded = container.classList.toggle("showAll");
			toggle.textContent = expanded ? "hide" : "show all";
			toggle.setAttribute("aria-expanded", String(expanded));
		});
	});
}

/* ===== Collapsible Summaries ===== */

// Same key and values as the default template
const SUMMARY_STATE_KEY = "summaryCollapsed";

function summariesCollapsed() {
	try {
		return localStorage.getItem(SUMMARY_STATE_KEY) === "collapse";
	} catch (_error) {
		return false; // Storage can be unavailable, e.g. blocked by the browser
	}
}

function saveSummariesCollapsed(collapsed) {
	try {
		localStorage.setItem(SUMMARY_STATE_KEY, collapsed ? "collapse" : "expand");
	} catch (_error) {
		// The toggle still works, it is just not remembered
	}
}

function wrapSummaryDetail(node) {
	const detail = document.createElement("span");
	detail.className = "summary_detail";
	node.replaceWith(detail);
	detail.appendChild(node);
}

// Wrap everything but the method name, so that CSS can hide it
function markSignatureDetails(signature) {
	let keep = signature.querySelector("strong");
	while (keep && keep !== signature) {
		const parent = keep.parentElement;
		Array.from(parent.childNodes).forEach((node) => {
			if (node !== keep && node.textContent.trim()) wrapSummaryDetail(node);
		});
		keep = parent;
	}
}

// Wrap the "=" that follows the constant name, so that CSS can hide it
function markConstantDetails(term) {
	const name = term.firstChild;
	const index = name ? name.textContent.indexOf("=") : -1;
	if (name?.nodeType === Node.TEXT_NODE && index >= 0) {
		wrapSummaryDetail(name.splitText(index));
	}
}

function hookSummaryToggles(toggleSelector, listSelector) {
	const toggles = Array.from(document.querySelectorAll(toggleSelector));
	const lists = document.querySelectorAll(listSelector);

	const setCollapsed = (collapsed) => {
		lists.forEach((list) => {
			list.classList.toggle("compact", collapsed);
		});
		toggles.forEach((toggle) => {
			toggle.textContent = collapsed ? "expand" : "collapse";
			toggle.setAttribute("aria-expanded", String(!collapsed));
		});
	};

	toggles.forEach((toggle) => {
		toggle.setAttribute("role", "button");
		toggle.addEventListener("click", (e) => {
			e.preventDefault();
			const collapsed = toggle.getAttribute("aria-expanded") === "true";
			setCollapsed(collapsed);
			saveSummariesCollapsed(collapsed);
		});
	});

	setCollapsed(summariesCollapsed());
}

document.addEventListener("DOMContentLoaded", () => {
	hookInheritanceTree();

	document
		.querySelectorAll("ul.summary .summary_signature")
		.forEach(markSignatureDetails);
	document.querySelectorAll("dl.constants > dt").forEach(markConstantDetails);
	hookSummaryToggles(".summary_toggle", "ul.summary");
	hookSummaryToggles(".constants_summary_toggle", "dl.constants");
});
