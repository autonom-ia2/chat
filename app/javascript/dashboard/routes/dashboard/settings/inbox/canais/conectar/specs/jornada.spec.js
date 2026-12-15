// #3910 — o mapa de flags por canal da jornada de conectar: cada formulário abre a jornada só com a flag dele, e Quem
// atende e Pronto abrem com a flag de qualquer canal da jornada.
import {
  FLAG_DO_CELULAR,
  FLAG_DO_EMAIL,
  FLAG_DO_OFICIAL,
  FLAG_POR_CANAL,
  ROTAS,
  chaveDoCanal,
  ehRotaDaJornada,
  jornadaLigadaNaRota,
  rotaDoPasso,
} from '../jornada';

const formulario = subPage => ({
  name: 'settings_inboxes_page_channel',
  params: { sub_page: subPage },
});
const soCom = flag => nome => nome === flag;

describe('jornada de conectar', () => {
  it.each(Object.entries(FLAG_POR_CANAL))(
    'o formulário %s abre a jornada só com a flag dele',
    (subPage, flag) => {
      expect(ehRotaDaJornada(formulario(subPage))).toBe(true);
      expect(jornadaLigadaNaRota(formulario(subPage), soCom(flag))).toBe(true);
      expect(jornadaLigadaNaRota(formulario(subPage), () => false)).toBe(false);
      const outra = Object.values(FLAG_POR_CANAL).find(
        outraFlag => outraFlag !== flag
      );
      expect(jornadaLigadaNaRota(formulario(subPage), soCom(outra))).toBe(
        false
      );
    }
  );

  it('formulário de canal sem jornada fica de fora', () => {
    expect(ehRotaDaJornada(formulario('telegram'))).toBe(false);
  });

  it.each(Object.values(ROTAS))(
    'a rota %s abre com a flag de qualquer canal da jornada',
    nome => {
      Object.values(FLAG_POR_CANAL).forEach(flag => {
        expect(jornadaLigadaNaRota({ name: nome }, soCom(flag))).toBe(true);
      });
      expect(jornadaLigadaNaRota({ name: nome }, () => false)).toBe(false);
    }
  );

  it('acha a chave do canal pelo tipo', () => {
    expect(chaveDoCanal({ channel_type: 'Channel::Email' })).toBe('email');
    expect(chaveDoCanal({ channel_type: 'Channel::WebWidget' })).toBe(
      'website'
    );
    expect(chaveDoCanal({ channel_type: 'Channel::Instagram' })).toBe(
      'instagram'
    );
    expect(chaveDoCanal({ channel_type: 'Channel::FacebookPage' })).toBe(
      'facebook'
    );
    expect(chaveDoCanal({ channel_type: 'Channel::Whatsapp' })).toBe(
      'whatsapp'
    );
    expect(
      chaveDoCanal({ channel_type: 'Channel::TwilioSms', medium: 'whatsapp' })
    ).toBe('whatsapp');
    expect(
      chaveDoCanal({ channel_type: 'Channel::Api', waha_provider: true })
    ).toBe('whatsapp_api');
  });

  it('as flags de antes continuam no mapa', () => {
    expect(FLAG_POR_CANAL).toMatchObject({
      whatsapp_api: FLAG_DO_CELULAR,
      whatsapp: FLAG_DO_OFICIAL,
      email: FLAG_DO_EMAIL,
    });
  });

  it('o passo leva a IA e o que aconteceu com o código do site, e mais nada', () => {
    const rota = {
      params: { accountId: '7', inbox_id: '51' },
      query: { ia: '1', site: 'whatsapp', modo: 'eu' },
    };
    expect(rotaDoPasso(rota, ROTAS.QUEM)).toEqual({
      name: ROTAS.QUEM,
      params: { accountId: '7', inbox_id: '51' },
      query: { ia: '1', site: 'whatsapp' },
    });
    expect(rotaDoPasso({ ...rota, query: {} }, ROTAS.PRONTO).query).toEqual({});
  });
});
