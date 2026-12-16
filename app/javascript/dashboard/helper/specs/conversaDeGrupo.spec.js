import { conversaDeGrupo } from '../conversaDeGrupo';

const conversa = (atributos, extras = {}) => ({
  meta: { channel: 'Channel::Api', sender: { custom_attributes: atributos } },
  ...extras,
});

describe('conversaDeGrupo (#3943)', () => {
  it.each([
    ['grupo', { waha_whatsapp_chat_id: '120363000000000001@g.us' }, true],
    ['transmissão', { waha_whatsapp_chat_id: '1788@broadcast' }, true],
    ['canal', { waha_whatsapp_chat_id: '1203@newsletter' }, true],
    [
      'grupo só no jid',
      { waha_whatsapp_chat_id: ' ', waha_whatsapp_jid: '1203@G.US ' },
      true,
    ],
    ['cliente', { waha_whatsapp_chat_id: '5511900000000@c.us' }, false],
    [
      'cliente no chat_id vence o jid',
      { waha_whatsapp_chat_id: '1@lid', waha_whatsapp_jid: '1203@g.us' },
      false,
    ],
    ['sem chat id', {}, false],
  ])('%s', (_nome, atributos, esperado) => {
    expect(conversaDeGrupo(conversa(atributos))).toBe(esperado);
  });

  it('pelo websocket: o canal na raiz e o chat id no vínculo com a caixa', () => {
    expect(
      conversaDeGrupo({
        channel: 'Channel::Whatsapp',
        meta: { sender: {} },
        contact_inbox: { source_id: '1203@g.us' },
      })
    ).toBe(true);
  });

  it('fora do WhatsApp, nunca é grupo', () => {
    const atributos = { waha_whatsapp_chat_id: '1203@g.us' };
    expect(
      conversaDeGrupo({
        meta: {
          channel: 'Channel::Email',
          sender: { custom_attributes: atributos },
        },
      })
    ).toBe(false);
    expect(conversaDeGrupo(undefined)).toBe(false);
  });
});
