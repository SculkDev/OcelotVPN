#ifndef OCELOT_SHIM_H
#define OCELOT_SHIM_H

#include "openconnect.h"

/*
 * Swift cannot implement a C variadic function, and libopenconnect's progress
 * callback is one. This shim formats the message and hands the result to a
 * plain, non-variadic callback that Swift can provide.
 */
typedef void (*ocelot_log_fn)(void *privdata, int level, const char *message);

/* The OC_CMD_* macros are character literals, which Swift cannot import.
 * An enum carries the same values in a form it can see. */
enum ocelot_command {
	OCELOT_CMD_CANCEL = OC_CMD_CANCEL,
	OCELOT_CMD_PAUSE  = OC_CMD_PAUSE,
	OCELOT_CMD_DETACH = OC_CMD_DETACH,
	OCELOT_CMD_STATS  = OC_CMD_STATS,
};

/* Creates a vpninfo whose progress callback funnels into `log`. */
struct openconnect_info *ocelot_vpninfo_new(
	const char *useragent,
	openconnect_validate_peer_cert_vfn validate_peer_cert,
	openconnect_process_auth_form_vfn process_auth_form,
	ocelot_log_fn log,
	void *privdata);

/* Walks a form's option list; `index` is 0-based. Returns NULL past the end.
 * Swift can follow the `next` pointers itself, but going through one place
 * keeps the pointer arithmetic in C where it belongs. */
struct oc_form_opt *ocelot_form_opt_at(struct oc_auth_form *form, int index);
int ocelot_form_opt_count(struct oc_auth_form *form);

/* oc_form_opt_select is oc_form_opt with extra fields; this is the cast. */
struct oc_form_opt_select *ocelot_as_select(struct oc_form_opt *opt);

#endif /* OCELOT_SHIM_H */
