select cron.schedule('private-finance-sync','17 */6 * * *','select pf_internal.dispatch()');
