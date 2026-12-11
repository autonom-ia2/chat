// #3669 — "No seu site": o código que vai no site e os links que levam o código a quem cuida dele.
import {
  BOTAO_PADRAO,
  codigoComBotao,
  guardarBotao,
  lerBotao,
  linkDoEmail,
  linkDoWhatsapp,
} from '../codigoDoSite';

// O mesmo recuo do Channel::WebWidget#web_widget_script.
const SCRIPT =
  '\n    <script>\n      (function(d,t) {\n        var g=d.createElement(t);\n      })(document,"script");\n    </script>\n  ';

describe('codigoDoSite', () => {
  beforeEach(() => localStorage.clear());

  it('reads the default button when nothing is stored, and what was stored for that channel', () => {
    expect(lerBotao(7)).toEqual(BOTAO_PADRAO);
    guardarBotao(7, {
      position: 'left',
      type: 'expanded_bubble',
      launcherTitle: 'Fale com a gente',
    });
    expect(lerBotao(7)).toEqual({
      position: 'left',
      type: 'expanded_bubble',
      launcherTitle: 'Fale com a gente',
    });
    expect(lerBotao(8)).toEqual(BOTAO_PADRAO);
  });

  it('puts the button options right after <script>, like the old screen', () => {
    const codigo = codigoComBotao(SCRIPT, '\n  window.chatwootSettings = {};');
    expect(codigo).toContain(
      '<script>\n  window.chatwootSettings = {};\n      (function(d,t)'
    );
    expect(codigoComBotao('', 'x')).toBe('');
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
    expect(linkDoWhatsapp({ numero: '+5511987654321', texto: 'Olá!' })).toBe(
      'https://wa.me/5511987654321?text=Ol%C3%A1!'
    );
  });
});
