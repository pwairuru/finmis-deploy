(function(window) {
  window["env"] = window["env"] || {};

  window["env"]["fineractApiUrls"] = '';
  window["env"]["fineractApiUrl"]  = '';

  window["env"]["apiProvider"] = '/fineract-provider/api';
  window["env"]["apiVersion"]  = '/v1';
  window["env"]["apiActuator"] = '/fineract-provider';

  window["env"]["fineractPlatformTenantId"]  = 'autoinsights';
  window["env"]["fineractPlatformTenantIds"] = 'autoinsights';

  window['env']['tenantLogoUrl'] = '';

  window["env"]["defaultLanguage"] = 'en-US';
  window["env"]["supportedLanguages"] = 'en-US';

  window['env']['preloadClients'] = 'true';
  window['env']['defaultCharDelimiter'] = ',';

  window['env']['allowServerSwitch'] = 'false';
  window['env']['displayBackEndInfo'] = 'false';
  window['env']['displayTenantSelector'] = 'true';

  window['env']['waitTimeForNotifications'] = '60';
  window['env']['waitTimeForCOBCatchUp'] = '30';
  window['env']['sessionIdleTimeout'] = '0';

  window['env']['oauthServerEnabled'] = false;
  window['env']['oauthServerUrl'] = '';
  window['env']['oauthAppId'] = '';

  window['env']['httpCacheEnabled'] = false;
  window['env']['minPasswordLength'] = '12';

  window['env']['vNextApiUrl'] = '';
  window['env']['vNextApiProvider'] = '';
  window['env']['vNextApiVersion'] = '';
  window['env']['interbankTransfers'] = false;

  window['env']['oidcServerEnabled'] = false;
  window['env']['oidcBaseUrl'] = '';
  window['env']['oidcClientId'] = '';
  window['env']['oidcApiUrl'] = '';
  window['env']['oidcFrontUrl'] = '';
})(this);
