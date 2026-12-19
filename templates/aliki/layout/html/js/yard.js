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

document.addEventListener("DOMContentLoaded", hookInheritanceTree);
