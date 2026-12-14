import {
  getBubbleSettings,
  getBubbleView,
  getWidgetStyle,
  hasBubbleInCode,
  isExpandedView,
  isFlatWidgetStyle,
} from '../settingsHelper';

describe('#getBubbleView', () => {
  it('returns correct view', () => {
    expect(getBubbleView('')).toEqual('standard');
    expect(getBubbleView('standard')).toEqual('standard');
    expect(getBubbleView('expanded_bubble')).toEqual('expanded_bubble');
  });
});

describe('#isExpandedView', () => {
  it('returns true if it is expanded view', () => {
    expect(isExpandedView('')).toEqual(false);
    expect(isExpandedView('standard')).toEqual(false);
    expect(isExpandedView('expanded_bubble')).toEqual(true);
  });
});

describe('#getWidgetStyle', () => {
  it('returns correct view', () => {
    expect(getWidgetStyle('')).toEqual('standard');
    expect(getWidgetStyle('standard')).toEqual('standard');
    expect(getWidgetStyle('flat')).toEqual('flat');
  });
});

describe('#isFlatWidgetStyle', () => {
  it('returns true if it is expanded view', () => {
    expect(isFlatWidgetStyle('')).toEqual(false);
    expect(isFlatWidgetStyle('standard')).toEqual(false);
    expect(isFlatWidgetStyle('flat')).toEqual(true);
  });
});

describe('#getBubbleSettings', () => {
  const canal = {
    bubblePosition: 'left',
    bubbleType: 'expanded_bubble',
    launcherTitle: 'Fale com a gente',
  };

  it('uses the button saved on the channel when the site did not write one', () => {
    expect(getBubbleSettings({}, canal)).toEqual({
      position: 'left',
      type: 'expanded_bubble',
      launcherTitle: 'Fale com a gente',
    });
    expect(getBubbleSettings(undefined, canal).position).toEqual('left');
  });

  it('keeps what the site wrote in chatwootSettings above the channel', () => {
    expect(
      getBubbleSettings(
        { position: 'right', type: 'standard', launcherTitle: 'Oi' },
        canal
      )
    ).toEqual({ position: 'right', type: 'standard', launcherTitle: 'Oi' });
  });

  it('falls back to the old defaults with nothing on either side', () => {
    expect(getBubbleSettings()).toEqual({
      position: 'right',
      type: 'standard',
      launcherTitle: '',
    });
    expect(getBubbleSettings({ position: 'top' }, {}).position).toEqual(
      'right'
    );
  });
});

// #3753 (A) — o servidor fica sabendo se o código do site traz o botão escrito: aí a escolha do painel não muda o site.
describe('#hasBubbleInCode', () => {
  it('is false when the site wrote nothing about the button', () => {
    expect(hasBubbleInCode()).toEqual(false);
    expect(hasBubbleInCode({})).toEqual(false);
    expect(hasBubbleInCode({ locale: 'pt_BR', launcherTitle: '' })).toEqual(
      false
    );
  });

  it('is true with any of the three written in the code', () => {
    expect(hasBubbleInCode({ position: 'right' })).toEqual(true);
    expect(hasBubbleInCode({ type: 'standard' })).toEqual(true);
    expect(hasBubbleInCode({ launcherTitle: 'Oi' })).toEqual(true);
  });
});
