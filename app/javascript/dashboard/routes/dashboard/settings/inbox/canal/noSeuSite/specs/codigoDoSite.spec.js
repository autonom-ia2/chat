// #3669 — "No seu site": o código que vai no site e os links que levam o código a quem cuida dele.
// #3753 — o botão do chat fica no canal; o que a tela de antes guardou neste navegador só é lido para oferecer uma vez.
import {
  BOTAO_PADRAO,
  botaoDoCanal,
  diaDaVisita,
  esquecerBotaoDoNavegador,
  lerBotaoDoNavegador,
  linkDoEmail,
  linkDoWhatsapp,
  mesmoBotao,
  vistoNoSite,
} from '../codigoDoSite';

describe('codigoDoSite', () => {
  beforeEach(() => localStorage.clear());

  it('reads the button the channel keeps, with the old defaults for anything unknown', () => {
    expect(botaoDoCanal({})).toEqual(BOTAO_PADRAO);
    expect(
      botaoDoCanal({
        bubble_position: 'left',
        bubble_type: 'expanded_bubble',
        launcher_title: 'Fale conosco',
      })
    ).toEqual({
      position: 'left',
      type: 'expanded_bubble',
      launcherTitle: 'Fale conosco',
    });
    expect(botaoDoCanal({ bubble_position: 'top' }).position).toBe('right');
  });

  it('reads what this browser kept for that channel, and forgets it', () => {
    expect(lerBotaoDoNavegador(7)).toBeNull();
    localStorage.setItem(
      'widgetBubble_7',
      JSON.stringify({ position: 'left', type: 'standard' })
    );
    expect(lerBotaoDoNavegador(7)).toEqual({
      position: 'left',
      type: 'standard',
      launcherTitle: '',
    });
    expect(lerBotaoDoNavegador(8)).toBeNull();
    esquecerBotaoDoNavegador(7);
    expect(lerBotaoDoNavegador(7)).toBeNull();
  });

  it('compares the text only on the button with text', () => {
    const redondo = { position: 'right', type: 'standard', launcherTitle: '' };
    expect(mesmoBotao(redondo, { ...redondo, launcherTitle: 'Oi' })).toBe(true);
    expect(mesmoBotao(redondo, { ...redondo, position: 'left' })).toBe(false);
    const comTexto = { ...redondo, type: 'expanded_bubble' };
    expect(
      mesmoBotao(
        { ...comTexto, launcherTitle: 'Oi ' },
        { ...comTexto, launcherTitle: 'Oi' }
      )
    ).toBe(true);
    expect(mesmoBotao(comTexto, { ...comTexto, launcherTitle: 'Oi' })).toBe(
      false
    );
  });

  it('builds the e-mail and WhatsApp links with the message already written', () => {
    expect(
      linkDoEmail({
        para: ' ti@lojaexemplo.com ',
        assunto: 'Chat & site',
        corpo: 'Oi\n<script>',
      })
    ).toBe(
      'mailto:ti@lojaexemplo.com?subject=Chat%20%26%20site&body=Oi%0A%3Cscript%3E'
    );
    expect(linkDoWhatsapp('Olá!')).toBe('https://wa.me/?text=Ol%C3%A1!');
  });
});

// #3687 — onde e quando o chat foi visto no site.
describe('vistoNoSite', () => {
  const agora = new Date(2026, 11, 14, 10, 40).getTime();
  const segundos = data => Math.floor(data / 1000);

  it('is unknown until the chat loads on the site', () => {
    expect(vistoNoSite({}, agora)).toEqual({ estado: 'nunca' });
  });

  it('shows the site host and keeps the last visit for a week', () => {
    const visita = vistoNoSite(
      {
        site_last_seen_at: segundos(agora - 6 * 24 * 60 * 60 * 1000),
        site_last_seen_origin: 'https://lojaexemplo.com.br',
      },
      agora
    );
    expect(visita.estado).toBe('visto');
    expect(visita.site).toBe('lojaexemplo.com.br');
  });

  it('asks to check after a week without visits', () => {
    expect(
      vistoNoSite(
        {
          site_last_seen_at: segundos(agora - 8 * 24 * 60 * 60 * 1000),
          site_last_seen_origin: 'http://localhost:8080',
        },
        agora
      )
    ).toMatchObject({ estado: 'faz_tempo', site: 'localhost:8080' });
  });
});

describe('diaDaVisita', () => {
  const agora = new Date(2026, 11, 14, 0, 30);

  it('tells today, yesterday or another day by the calendar', () => {
    expect(diaDaVisita(new Date(2026, 11, 14, 0, 5), agora)).toBe('HOJE');
    expect(diaDaVisita(new Date(2026, 11, 13, 23, 50), agora)).toBe('ONTEM');
    expect(diaDaVisita(new Date(2026, 11, 12, 10, 0), agora)).toBe('DIA');
  });
});
