import { IFrameHelper } from '../IFrameHelper';
import { widgetHolder } from '../bubbleHelpers';

// #3753 — o chat que já está no site lê o botão do canal quando o iframe carrega; o chatwootSettings do site vale primeiro.
describe('IFrameHelper.applyBubbleSettings', () => {
  beforeEach(() => {
    window.chatwootSettings = {};
    window.$chatwoot = {
      position: 'right',
      type: 'standard',
      launcherTitle: '',
    };
    widgetHolder.className = 'woot-widget-holder woot-elements--right';
  });

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('applies the channel button and moves the holder to its corner', () => {
    IFrameHelper.applyBubbleSettings({
      bubblePosition: 'left',
      bubbleType: 'expanded_bubble',
      launcherTitle: 'Fale com a gente',
    });

    expect(window.$chatwoot).toMatchObject({
      position: 'left',
      type: 'expanded_bubble',
      launcherTitle: 'Fale com a gente',
    });
    expect(widgetHolder.classList.contains('woot-elements--left')).toBe(true);
    expect(widgetHolder.classList.contains('woot-elements--right')).toBe(false);
  });

  it('keeps what the site wrote in chatwootSettings', () => {
    window.chatwootSettings = { position: 'right', type: 'standard' };

    IFrameHelper.applyBubbleSettings({
      bubblePosition: 'left',
      bubbleType: 'expanded_bubble',
      launcherTitle: 'Oi',
    });

    expect(window.$chatwoot).toMatchObject({
      position: 'right',
      type: 'standard',
      launcherTitle: 'Oi',
    });
  });

  it('does nothing once the bubble is on the page', () => {
    const holder = document.createElement('div');
    holder.className = 'woot--bubble-holder';
    document.body.appendChild(holder);

    IFrameHelper.applyBubbleSettings({ bubblePosition: 'left' });

    expect(window.$chatwoot.position).toBe('right');
  });
});

// #3687 e #3753 (A) — o endereço do chat diz ao servidor se o código do site traz o botão escrito.
describe('IFrameHelper.getUrl', () => {
  const origem = encodeURIComponent(window.location.origin);
  const doChat = () =>
    IFrameHelper.getUrl({ baseUrl: 'https://app.test', websiteToken: 'abc' });

  it('tells the server the button comes from the channel', () => {
    window.chatwootSettings = { locale: 'pt_BR' };
    expect(doChat()).toEqual(
      `https://app.test/widget?website_token=abc&cw_bubble=channel&cw_origin=${origem}`
    );
  });

  it('tells the server the button is written in the site code', () => {
    window.chatwootSettings = { position: 'left' };
    expect(doChat()).toEqual(
      `https://app.test/widget?website_token=abc&cw_bubble=code&cw_origin=${origem}`
    );
  });

  it('works on sites without chatwootSettings', () => {
    delete window.chatwootSettings;
    expect(doChat()).toContain('&cw_bubble=channel');
  });
});
