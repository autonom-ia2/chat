import { defineComponent, h, ref } from 'vue';
import { DOMWrapper, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/conversaCanal.json';
import { provideMessageContext } from '../../message/provider.js';
import DocumentoDoWhatsapp from '../midia/DocumentoDoWhatsapp.vue';
import { comoAbrirDocumento } from '../midia/comoAbrirDocumento';
import ArquivoComum from '../../message/bubbles/File.vue';

// #3466: o documento abre dentro do painel, sem baixar, como a foto e o vídeo.
const DAQUI = `${window.location.origin}/rails/active_storage/blobs/redirect/abc--1/`;
const PDF = { dataUrl: `${DAQUI}proposta.pdf`, contentType: 'application/pdf' };
const FOTO = { dataUrl: `${DAQUI}orcamento.png`, contentType: 'image/png' };
const PLANILHA = {
  dataUrl: `${DAQUI}precos.xlsx`,
  contentType:
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
};
const COMPUTADOR = { toque: false, visualizadorDePdf: true };
const CELULAR = { toque: true, visualizadorDePdf: true };

describe('o que o toque no documento faz (#3466)', () => {
  it('no computador, PDF abre no painel e foto na galeria', () => {
    expect(comoAbrirDocumento(PDF, COMPUTADOR)).toBe('pdf');
    expect(comoAbrirDocumento(FOTO, COMPUTADOR)).toBe('imagem');
    ['image/jpeg', 'image/webp', 'image/gif'].forEach(contentType => {
      expect(comoAbrirDocumento({ ...FOTO, contentType }, COMPUTADOR)).toBe(
        'imagem'
      );
    });
  });

  it('no celular, PDF e foto abrem no visualizador do aparelho', () => {
    expect(comoAbrirDocumento(PDF, CELULAR)).toBe('aba');
    expect(comoAbrirDocumento(FOTO, CELULAR)).toBe('aba');
  });

  it('navegador de computador sem visualizador de PDF manda o PDF para a aba', () => {
    expect(
      comoAbrirDocumento(PDF, { toque: false, visualizadorDePdf: false })
    ).toBe('aba');
  });

  it('HTML, SVG, XML e o resto nunca abrem no painel: baixam', () => {
    [
      'text/html',
      'image/svg+xml',
      'application/xhtml+xml',
      'text/xml',
      'application/zip',
      PLANILHA.contentType,
      '',
    ].forEach(contentType => {
      expect(
        comoAbrirDocumento({ ...PDF, contentType }, COMPUTADOR),
        contentType
      ).toBe('baixar');
    });
    expect(comoAbrirDocumento({ dataUrl: PDF.dataUrl }, COMPUTADOR)).toBe(
      'baixar'
    );
  });

  it('decide pelo tipo do conteúdo, não pela extensão do nome', () => {
    const htmlComNomeDePdf = { ...PDF, contentType: 'text/html' };
    expect(comoAbrirDocumento(htmlComNomeDePdf, COMPUTADOR)).toBe('baixar');
    expect(
      comoAbrirDocumento({ ...PDF, contentType: 'Application/PDF' }, COMPUTADOR)
    ).toBe('pdf');
  });

  it('link de fora do Active Storage não abre no painel', () => {
    ['https://cdn.externo.test/a.pdf', '', undefined].forEach(dataUrl => {
      expect(comoAbrirDocumento({ ...PDF, dataUrl }, COMPUTADOR)).toBe(
        'baixar'
      );
    });
  });
});

describe('toque no cartão do documento (#3466)', () => {
  let cartao;
  let clicados;
  // A visualização vai para o <body> (Teleport), fora do cartão.
  const noCorpo = seletor =>
    new DOMWrapper(document.body.querySelector(seletor));
  const aberta = () =>
    Boolean(document.body.querySelector('[data-visualizador-do-documento]'));
  // `detail` é o número de cliques: 0 quando o "clique" vem do teclado (Enter/Espaço).
  const clicar = async (elemento, detail = 1) => {
    elemento.dispatchEvent(new MouseEvent('click', { bubbles: true, detail }));
    await cartao.vm.$nextTick();
  };
  const montar = anexo =>
    mount(
      defineComponent({
        setup() {
          provideMessageContext({
            orientation: ref('left'),
            sender: ref({ id: 9, name: 'Carlos' }),
            createdAt: ref(1765100000),
            attachments: ref([{ fileType: 'file', fileSize: 2048, ...anexo }]),
          });
          return () => h(DocumentoDoWhatsapp);
        },
      }),
      {
        attachTo: document.body,
        global: {
          plugins: [
            createI18n({
              legacy: false,
              locale: 'en',
              messages: { en },
              missingWarn: false,
              fallbackWarn: false,
            }),
          ],
          stubs: { GalleryView: true },
        },
      }
    );

  beforeEach(() => {
    clicados = [];
    vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(
      function registrar() {
        clicados.push({ href: this.href, download: this.download });
      }
    );
  });
  afterEach(() => {
    cartao?.unmount();
    vi.restoreAllMocks();
    vi.useRealTimers();
    delete window.matchMedia;
  });

  it('PDF: o toque abre a visualização com o arquivo inline, quem mandou e quando', async () => {
    cartao = montar(PDF);
    await clicar(cartao.find('[data-documento-do-whatsapp]').element);

    const visualizador = noCorpo('[data-visualizador-do-documento]');
    expect(aberta()).toBe(true);
    expect(visualizador.attributes('role')).toBe('dialog');
    expect(visualizador.find('iframe').attributes('src')).toBe(PDF.dataUrl);
    expect(visualizador.text()).toContain('proposta.pdf');
    expect(visualizador.text()).toContain('Carlos •');
    expect(
      visualizador.find('[data-baixar-no-visualizador]').attributes('href')
    ).toContain('disposition=attachment');
    expect(clicados).toHaveLength(0);
  });

  it('Fechar e Esc fecham, e o foco volta ao cartão', async () => {
    cartao = montar(PDF);
    await clicar(cartao.find('[data-abrir-documento]').element);
    expect(document.activeElement).toBe(
      document.body.querySelector('[data-visualizador-do-documento]')
    );
    await clicar(document.body.querySelector('[data-fechar-visualizador]'));
    expect(aberta()).toBe(false);
    expect(document.activeElement).toBe(
      cartao.find('[data-abrir-documento]').element
    );

    await clicar(cartao.find('[data-abrir-documento]').element);
    expect(aberta()).toBe(true);
    window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
    await cartao.vm.$nextTick();
    expect(aberta()).toBe(false);
  });

  it('aberto pelo teclado, o foco vai para o Fechar', async () => {
    cartao = montar(PDF);
    await clicar(cartao.find('[data-abrir-documento]').element, 0);
    expect(document.activeElement).toBe(
      document.body.querySelector('[data-fechar-visualizador]')
    );
  });

  it('PDF que demora: depois de alguns segundos, oferece baixar', async () => {
    vi.useFakeTimers();
    cartao = montar(PDF);
    await clicar(cartao.find('[data-documento-do-whatsapp]').element);
    expect(noCorpo('[data-abrindo-documento]').exists()).toBe(true);
    expect(noCorpo('[data-baixar-quando-demora]').exists()).toBe(false);

    vi.advanceTimersByTime(8000);
    await cartao.vm.$nextTick();
    expect(noCorpo('[data-baixar-quando-demora]').exists()).toBe(true);

    document.body.querySelector('iframe').dispatchEvent(new Event('load'));
    await cartao.vm.$nextTick();
    expect(noCorpo('[data-abrindo-documento]').exists()).toBe(false);
  });

  it('foto-documento abre na galeria, como imagem', async () => {
    cartao = montar(FOTO);
    await cartao.find('[data-documento-do-whatsapp]').trigger('click');

    const galeria = cartao.findComponent({ name: 'GalleryView' });
    expect(galeria.exists()).toBe(true);
    expect(galeria.props('attachment')).toMatchObject({
      file_type: 'image',
      data_url: FOTO.dataUrl,
    });
    expect(aberta()).toBe(false);
  });

  it('planilha: o toque baixa, como antes', async () => {
    cartao = montar(PLANILHA);
    await cartao.find('[data-documento-do-whatsapp]').trigger('click');

    expect(clicados).toHaveLength(1);
    expect(clicados[0].href).toContain('disposition=attachment');
    expect(clicados[0].download).toBe('precos.xlsx');
    expect(aberta()).toBe(false);
    expect(cartao.find('[data-abrir-documento]').attributes('aria-label')).toBe(
      'Download precos.xlsx'
    );
  });

  it('o botão de baixar do cartão só baixa, não abre', async () => {
    cartao = montar(PDF);
    await cartao.find('[data-baixar-documento]').trigger('click');
    expect(aberta()).toBe(false);
    expect(cartao.find('[data-abrir-documento]').attributes('aria-label')).toBe(
      'Open proposta.pdf'
    );
  });

  it('no celular, o PDF abre noutra aba, no visualizador do aparelho', async () => {
    window.matchMedia = vi.fn(() => ({ matches: true }));
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);
    cartao = montar(PDF);
    await cartao.find('[data-documento-do-whatsapp]').trigger('click');

    expect(abrir).toHaveBeenCalledWith(
      PDF.dataUrl,
      '_blank',
      'noopener,noreferrer'
    );
    expect(aberta()).toBe(false);
  });

  it('o Esc que fecha fica marcado, para os outros ouvintes o ignorarem', async () => {
    cartao = montar(PDF);
    await clicar(cartao.find('[data-abrir-documento]').element);
    const esc = new KeyboardEvent('keydown', {
      key: 'Escape',
      cancelable: true,
    });
    window.dispatchEvent(esc);
    await cartao.vm.$nextTick();
    expect(esc.defaultPrevented).toBe(true);
    expect(aberta()).toBe(false);
  });

  it('Shift+Tab no começo da janela volta para o PDF, não para fora', async () => {
    cartao = montar(PDF);
    await clicar(cartao.find('[data-abrir-documento]').element);
    const [sentinelaDoComeco] = document.body.querySelectorAll(
      '[data-visualizador-do-documento] > span[tabindex="0"]'
    );
    sentinelaDoComeco.dispatchEvent(new FocusEvent('focus'));
    expect(document.activeElement).toBe(
      document.body.querySelector('[data-pdf-aberto]')
    );
  });

  it('quem arrasta para copiar o nome do arquivo não abre o documento', async () => {
    cartao = montar(PDF);
    const raiz = cartao.find('[data-documento-do-whatsapp]').element;
    vi.spyOn(window, 'getSelection').mockReturnValue({
      toString: () => 'proposta',
      anchorNode: raiz.querySelector('[data-abrir-documento] span'),
    });
    await clicar(raiz);
    expect(aberta()).toBe(false);
  });
});

describe('cartão comum dos outros canais, sem a pele (#3466)', () => {
  let cartao;
  const montarComum = anexo =>
    mount(
      defineComponent({
        setup() {
          provideMessageContext({
            orientation: ref('left'),
            sender: ref({ id: 9, name: 'Carlos' }),
            createdAt: ref(1765100000),
            attachments: ref([{ fileType: 'file', fileSize: 2048, ...anexo }]),
          });
          return () => h(ArquivoComum);
        },
      }),
      {
        attachTo: document.body,
        global: {
          plugins: [
            createI18n({
              legacy: false,
              locale: 'en',
              messages: {
                en: { ...en, CONVERSATION: { DOWNLOAD: 'Download' } },
              },
              missingWarn: false,
              fallbackWarn: false,
            }),
          ],
          // O balão em volta (cores, hora, remetente) não é o assunto aqui.
          stubs: {
            GalleryView: true,
            BaseBubble: { template: '<div><slot /></div>' },
          },
        },
      }
    );
  afterEach(() => cartao?.unmount());

  it('PDF: o botão vira "Abrir" e abre a visualização', async () => {
    cartao = montarComum(PDF);
    const botao = cartao.find('button');
    expect(botao.text()).toBe('Open');
    await botao.trigger('click');
    expect(
      document.body.querySelector('[data-visualizador-do-documento] iframe').src
    ).toBe(PDF.dataUrl);
  });

  it('planilha: continua o link de baixar', () => {
    cartao = montarComum(PLANILHA);
    const link = cartao.find('a');
    expect(link.text()).toBe('Download');
    expect(link.attributes('href')).toBe(PLANILHA.dataUrl);
  });
});
