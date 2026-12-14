import { BUBBLE_DESIGN, DARK_MODE, WIDGET_DESIGN } from './constants';

export const getBubbleView = type =>
  BUBBLE_DESIGN.includes(type) ? type : BUBBLE_DESIGN[0];

export const isExpandedView = type => getBubbleView(type) === BUBBLE_DESIGN[1];

export const getWidgetStyle = style =>
  WIDGET_DESIGN.includes(style) ? style : WIDGET_DESIGN[0];

export const isFlatWidgetStyle = style => style === 'flat';

export const getDarkMode = darkMode =>
  DARK_MODE.includes(darkMode) ? darkMode : DARK_MODE[0];

// #3753 — o botão do chat (canto, jeito e texto) fica no canal e chega com o chat. O que o código do site escreveu em
// window.chatwootSettings continua valendo por cima: quem já configurou por lá não vê o botão mudar sozinho.
export const getBubbleSettings = (siteSettings, channelConfig) => {
  const site = siteSettings || {};
  const canal = channelConfig || {};
  return {
    position:
      (site.position ?? canal.bubblePosition) === 'left' ? 'left' : 'right',
    type: getBubbleView(site.type ?? canal.bubbleType),
    launcherTitle: site.launcherTitle || canal.launcherTitle || '',
  };
};

// #3753 (A) — o código colado no site traz o botão escrito nele? Com qualquer um dos três, o que vale é o do código (como em
// getBubbleSettings), e a escolha salva no painel não muda o site. O chat avisa o servidor, que avisa a tela do canal.
export const hasBubbleInCode = siteSettings => {
  const site = siteSettings || {};
  return (
    site.position != null || site.type != null || Boolean(site.launcherTitle)
  );
};
