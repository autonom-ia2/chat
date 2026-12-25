import { ondeEstaOWhatsapp } from '../ondeEstaOWhatsapp';

const DO_CELULAR = {
  id: 1,
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_nunca_conectada: true,
};
const OFICIAL = { id: 2, channel_type: 'Channel::Whatsapp' };

describe('ondeEstaOWhatsapp', () => {
  it('sem WhatsApp, ela ainda não começou', () => {
    expect(ondeEstaOWhatsapp([])).toBeNull();
    expect(
      ondeEstaOWhatsapp([{ id: 3, channel_type: 'Channel::Email' }])
    ).toBeNull();
  });

  it('criou o canal e não leu o código: volta para o código', () => {
    expect(ondeEstaOWhatsapp([DO_CELULAR])).toEqual({
      passo: 'aparelho',
      canal: DO_CELULAR,
    });
  });

  it('trocou o número e saiu: volta para o mais novo', () => {
    const novo = { ...DO_CELULAR, id: 9 };
    expect(ondeEstaOWhatsapp([DO_CELULAR, novo]).canal).toBe(novo);
  });

  it('o que já conectou vale mais que o que ficou pela metade', () => {
    expect(ondeEstaOWhatsapp([DO_CELULAR, OFICIAL])).toEqual({
      passo: 'conectou',
      canal: OFICIAL,
    });
  });

  it('entre dois conectados, volta para o do teste que ela deixou no meio', () => {
    const outro = { ...OFICIAL, id: 8 };
    expect(ondeEstaOWhatsapp([OFICIAL, outro], 8).canal).toBe(outro);
    // O do teste caiu ou saiu: vale o que está funcionando.
    expect(ondeEstaOWhatsapp([OFICIAL, outro], 99).canal).toBe(OFICIAL);
  });

  it('o oficial com o cadastro pela metade termina no Facebook', () => {
    const canal = {
      ...OFICIAL,
      reauthorization_required: true,
      provider_config: { source: 'embedded_signup' },
    };
    expect(ondeEstaOWhatsapp([canal])).toEqual({ passo: 'oficial', canal });
  });
});
