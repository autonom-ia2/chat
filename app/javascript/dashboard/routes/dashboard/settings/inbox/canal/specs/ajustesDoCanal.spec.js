import { ajustesDoCanal } from '../ajustesDoCanal';

// #3669 — o que "Mais ajustes" mostra para cada tipo de canal.
describe('ajustesDoCanal', () => {
  it('WhatsApp do celular: escreve de novo e trocar de celular, sem o técnico da API', () => {
    const ajustes = ajustesDoCanal({
      channel_type: 'Channel::Api',
      waha_provider: 'waha',
    });

    expect(ajustes).toMatchObject({
      tipoDoNome: 'WHATSAPP',
      escreveDeNovo: true,
      nomeNasRespostas: false,
      centralDeAjuda: false,
      apiDeSempre: false,
      doCelular: true,
    });
  });

  it('chat do site: nome nas respostas e central de ajuda, sem escreve de novo', () => {
    expect(
      ajustesDoCanal({ channel_type: 'Channel::WebWidget' })
    ).toMatchObject({
      tipoDoNome: 'SITE',
      escreveDeNovo: false,
      nomeNasRespostas: true,
      centralDeAjuda: true,
    });
  });

  it('e-mail: nome nas respostas, sem central de ajuda', () => {
    expect(ajustesDoCanal({ channel_type: 'Channel::Email' })).toMatchObject({
      tipoDoNome: 'EMAIL',
      nomeNasRespostas: true,
      centralDeAjuda: false,
    });
  });

  it('API de sempre: endereço e segredo no técnico', () => {
    expect(ajustesDoCanal({ channel_type: 'Channel::Api' })).toMatchObject({
      tipoDoNome: 'OUTRO',
      escreveDeNovo: true,
      apiDeSempre: true,
      doCelular: false,
    });
  });

  it('WhatsApp oficial e Twilio pelo WhatsApp', () => {
    expect(
      ajustesDoCanal({ channel_type: 'Channel::Whatsapp' }).tipoDoNome
    ).toBe('OFICIAL');
    const twilio = ajustesDoCanal({
      channel_type: 'Channel::TwilioSms',
      medium: 'whatsapp',
    });
    expect(twilio).toMatchObject({
      tipoDoNome: 'WHATSAPP',
      escreveDeNovo: true,
    });
  });

  it('Line e Telegram: escreve de novo', () => {
    expect(
      ajustesDoCanal({ channel_type: 'Channel::Line' }).escreveDeNovo
    ).toBe(true);
    expect(ajustesDoCanal({ channel_type: 'Channel::Telegram' })).toMatchObject(
      { tipoDoNome: 'TELEGRAM', escreveDeNovo: true }
    );
  });
});
