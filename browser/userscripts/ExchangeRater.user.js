// ==UserScript==
// @name         Exchange Rate converteR
// @namespace    https://github.com/barsikus007/
// @version      0.1.2
// @author       barsikus007
// @description  Exchange rate converter on selection
// @icon         https://www.google.com/s2/favicons?sz=64&domain=exchangerate-api.com
// @downloadURL  https://raw.githubusercontent.com/barsikus007/config/master/browser/userscripts/ExchangeRater.user.js
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_registerMenuCommand
// @run-at       document-body
// ==/UserScript==

const defaultTargetCurrency = 'RUB';
const defaultRates = {
  RUB: 1,
  USD: 0.01,
  EUR: 0.009,
};
const currencyAliases = {
  RUB: '₽', // Russian Ruble
  USD: '$', // US Dollar
  EUR: '€', // Euro
  CRC: '₡', // Costa Rican Colón
  GBP: '£', // British Pound Sterling
  ILS: '₪', // Israeli New Sheqel
  INR: '₹', // Indian Rupee
  JPY: '¥', // Japanese Yen
  KRW: '₩', // South Korean Won
  NGN: '₦', // Nigerian Naira
  PHP: '₱', // Philippine Peso
  PLN: 'zł', // Polish Zloty
  PYG: '₲', // Paraguayan Guarani
  THB: '฿', // Thai Baht
  UAH: '₴', // Ukrainian Hryvnia
  VND: '₫', // Vietnamese Dong
};

const contextDivId = 'exchange-rate-context';
const refreshRate = 1000 * 60 * 60 * 24; // 24 hours
// const apiEndpoint = "https://api.exchangerate-api.com/v6/latest/";
const apiEndpoint = 'https://open.er-api.com/v6/latest/';

GM_registerMenuCommand('Choose Currency', () => {
  const currency = prompt('Type your Currency (RUB,USD,EUR)', 'RUB');
  if (currency) GM_setValue('targetCurrency', currency);
});

GM_registerMenuCommand('Update Rates', async () => {
  await updateCurrency();
  const rates = GM_getValue('rates', defaultRates);
  alert(`Updated:\n${JSON.stringify(rates)}`);
});

const updateCurrency = async () => {
  const targetCurrency = GM_getValue('targetCurrency', defaultTargetCurrency);
  const response = await fetch(apiEndpoint + targetCurrency);
  const data = await response.json();
  // console.log('data.rates: ', data.rates);
  if (!data.rates) return;
  GM_setValue('rates', data.rates);
  GM_setValue('lastUpdateTime', Date.now());
};

/**
 * @param {number} amount
 * @param {string} currencyId
 */
const convertCurrency = async (amount, currencyId) => {
  const targetCurrency = GM_getValue('targetCurrency', defaultTargetCurrency);
  if (GM_getValue('lastUpdateTime', 0) + refreshRate < Date.now()) {
    console.log('[ExchangeRater] Rates are outdated. Updating...');
    await updateCurrency();
  }
  const rates = GM_getValue('rates', defaultRates);
  return parseFloat(((amount / rates[currencyId]) * rates[targetCurrency]).toFixed(2));
};

/**
 * @param {MouseEvent} e
 * @param {string} popupText
 */
const renderContext = (e, popupText, textToCopy) => {
  // https://stackoverflow.com/a/73196291
  // find out how much (if any) user has scrolled
  const scrollTop = window.scrollY !== undefined ? window.scrollY : (document.documentElement || document.body.parentNode || document.body).scrollTop;

  // get cursor position
  const posX = e.clientX;
  const posY = e.clientY + 20 + scrollTop;

  // TODO: refactor: replace with https://violentmonkey.github.io/guide/using-modern-syntax/
  document.getElementById(contextDivId)?.remove();
  const contextDiv = document.createElement('div');
  const contextDivText = document.createElement('div');
  contextDiv.id = contextDivId;
  // TODO: refactor: use stylesheet with !important instead ?
  contextDiv.style.setProperty('position', 'absolute', 'important');
  contextDiv.style.setProperty('top', posY + 'px', 'important');
  contextDiv.style.setProperty('left', Math.abs(posX) + 'px', 'important');

  contextDiv.style.setProperty('color', 'white', 'important');
  contextDiv.style.setProperty('background-color', '#363636', 'important');
  contextDiv.style.setProperty('border', '1px solid #636363', 'important');
  contextDiv.style.setProperty('border-radius', '8px', 'important');
  contextDiv.style.setProperty('padding', '4px', 'important');

  contextDivText.innerHTML = popupText;
  contextDivText.style.setProperty('border-radius', '4px', 'important');
  contextDivText.style.setProperty('padding', '4px', 'important');
  contextDivText.style.setProperty('line-height', '20px', 'important');
  contextDivText.style.setProperty('font-family', 'Segoe UI, sans-serif', 'important');
  contextDivText.style.setProperty('cursor', 'default', 'important');

  contextDivText.onmouseover = () => {
    contextDivText.style.setProperty('background-color', '#444', 'important');
  };
  contextDivText.onmouseout = () => {
    contextDivText.style.backgroundColor = null;
  };
  contextDiv.onmousedown = () => {
    navigator.clipboard.writeText(textToCopy);
    window.getSelection().empty();
    // console.log("textToCopy: ", textToCopy);
  };
  contextDiv.appendChild(contextDivText);
  document.body.insertAdjacentElement('beforeend', contextDiv);
  // console.log("popupText: ", popupText);
};

window.addEventListener('mouseup', async (e) => {
  const selection = window.getSelection().toString();
  if (!selection.length) {
    document.getElementById(contextDivId)?.remove();
    return;
  }
  Object.entries(currencyAliases).forEach(async ([currencyId, currencySymbols]) => {
    for (const currency of [currencyId, currencySymbols]) {
      if (!selection.includes(currency)) {
        continue;
      }
      const processedSelection = selection
        .replace(currency, ' ')
        .replace(/\s/g, '')
        .replace(/[^\d.,]/g, '')
        .replace(',', '.');
      const amount = parseFloat(processedSelection);
      if (isNaN(amount)) {
        continue;
      }
      const convertedAmount = await convertCurrency(amount, currencyId);
      const targetCurrency = GM_getValue('targetCurrency', defaultTargetCurrency);
      const popupText = `${amount} ${currencyAliases[currencyId]} ≈ ${convertedAmount} ${currencyAliases[targetCurrency]}`;
      renderContext(e, popupText, convertedAmount);
      return;
    }
  });
  document.getElementById(contextDivId)?.remove();
});
