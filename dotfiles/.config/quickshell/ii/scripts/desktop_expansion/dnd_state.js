function effective(now, manual, preferences, sharing, sharingSuppressed) {
    const options = preferences || {};
    const until = Number(options.quietUntil || 0);
    return !!manual || (Number.isFinite(until) && until > now)
        || (!!options.automaticSharing && !!sharing && !sharingSuppressed);
}
function deadline(now, minutes) {
    const value = Number(minutes);
    if (!Number.isFinite(value) || value < 0 || value > 10080) return null;
    return value === 0 ? 0 : now + Math.round(value * 60000);
}
function update(all, changes) {
    const map = Object.assign({}, all || {});
    map.focus = Object.assign({}, map.focus || {}, changes || {});
    return map;
}
if (typeof module !== 'undefined') module.exports = {effective, deadline, update};
