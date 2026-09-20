#include "ocelot_shim.h"

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The registered Swift-side logger, stashed per vpninfo. There is only ever one
 * VPN session in this process, so a single slot is enough and avoids having to
 * hang a context struct off privdata. */
static ocelot_log_fn g_log;

static void __attribute__((format(printf, 3, 4)))
progress_trampoline(void *privdata, int level, const char *fmt, ...)
{
	if (!g_log)
		return;

	char stackbuf[1024];
	va_list args;

	va_start(args, fmt);
	int needed = vsnprintf(stackbuf, sizeof(stackbuf), fmt, args);
	va_end(args);

	if (needed < 0)
		return;

	if ((size_t)needed < sizeof(stackbuf)) {
		g_log(privdata, level, stackbuf);
		return;
	}

	/* Rare, but openconnect can log long certificate details. */
	char *heapbuf = malloc((size_t)needed + 1);
	if (!heapbuf) {
		g_log(privdata, level, stackbuf);
		return;
	}
	va_start(args, fmt);
	vsnprintf(heapbuf, (size_t)needed + 1, fmt, args);
	va_end(args);
	g_log(privdata, level, heapbuf);
	free(heapbuf);
}

/* openconnect writes a new XML config when the server sends one. Ocelot has no
 * use for it, and returning 0 tells the library we handled it. */
static int discard_new_config(void *privdata, const char *buf, int buflen)
{
	(void)privdata;
	(void)buf;
	(void)buflen;
	return 0;
}

struct openconnect_info *ocelot_vpninfo_new(
	const char *useragent,
	openconnect_validate_peer_cert_vfn validate_peer_cert,
	openconnect_process_auth_form_vfn process_auth_form,
	ocelot_log_fn log,
	void *privdata)
{
	g_log = log;
	return openconnect_vpninfo_new(useragent,
				       validate_peer_cert,
				       discard_new_config,
				       process_auth_form,
				       progress_trampoline,
				       privdata);
}

struct oc_form_opt *ocelot_form_opt_at(struct oc_auth_form *form, int index)
{
	if (!form || index < 0)
		return NULL;

	struct oc_form_opt *opt = form->opts;
	while (opt && index--)
		opt = opt->next;
	return opt;
}

int ocelot_form_opt_count(struct oc_auth_form *form)
{
	int count = 0;
	if (!form)
		return 0;
	for (struct oc_form_opt *opt = form->opts; opt; opt = opt->next)
		count++;
	return count;
}

struct oc_form_opt_select *ocelot_as_select(struct oc_form_opt *opt)
{
	return (struct oc_form_opt_select *)opt;
}
