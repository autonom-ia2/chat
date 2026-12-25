import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import DialogoAnexarPdf from '../../components/carteira/DialogoAnexarPdf.vue';
import EntradaDeFora from '../../components/carteira/EntradaDeFora.vue';
import ItemDoPdf from '../../components/carteira/trazer/pdfs/ItemDoPdf.vue';
import { recusa } from './apoio';

// #4222 — a leitura disse que o PDF não é uma apólice, e é: nos três caminhos
// a pessoa vê o PDF, diz que é com um toque e segue. Com o texto de verdade em
// pt_BR; a fonte é de mentira.
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: { maximumFileUploadSize: 40 } }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/components-next/TeleportWithDirection.vue', async () => ({
  default: (await import('./apoio')).TeleportFalso,
}));
vi.mock('dashboard/api/relacionamentosSeguros', () => ({ default: {} }));

withFullI18n('pt_BR');

const PERGUNTA = 'Este PDF é a apólice?';
const ARQUIVO = new File(['%PDF-1.4'], 'apolice.pdf', {
  type: 'application/pdf',
});
const OUTRO = new File(['%PDF-1.4 b'], 'outra.pdf', {
  type: 'application/pdf',
});
const marca = nome => `[data-carteira="${nome}"]`;
const mandar = async (tela, arquivo) => {
  const seletor = tela.find('input[type="file"]');
  Object.defineProperty(seletor.element, 'files', {
    value: [arquivo],
    configurable: true,
  });
  await seletor.trigger('change');
  await flushPromises();
};

let tela;
beforeEach(() => {
  URL.createObjectURL = vi.fn(() => 'blob:apolice');
  URL.revokeObjectURL = vi.fn();
  // O jsdom não abre <dialog> nem rola a tela.
  Element.prototype.scrollIntoView = vi.fn();
  HTMLDialogElement.prototype.showModal = vi.fn();
  HTMLDialogElement.prototype.close = vi.fn();
});
afterEach(() => {
  tela?.unmount();
  vi.useRealTimers();
});

describe('um PDF', () => {
  const abrir = async fonte => {
    tela = mount(DialogoAnexarPdf, {
      attachTo: document.body,
      props: {
        fonte: {
          usaDemo: false,
          resumo: vi.fn().mockResolvedValue({ leituraDePdf: true }),
          ...fonte,
        },
      },
    });
    tela.vm.abrir({ id: 7, tipo: 'auto', temPdf: false });
    await flushPromises();
  };

  it('pergunta com "Ver PDF", e um toque guarda', async () => {
    const guardarPdf = vi.fn().mockResolvedValue({ id: 7, temPdf: true });
    await abrir({
      lerPdf: vi.fn().mockRejectedValue(recusa('nao_e_apolice')),
      guardarPdf,
    });
    await mandar(tela, ARQUIVO);

    expect(tela.text()).toContain(PERGUNTA);
    expect(document.activeElement.textContent).toContain(PERGUNTA);
    expect(tela.find(marca('ver-pdf-escolhido')).attributes('href')).toBe(
      'blob:apolice'
    );

    await tela.find(marca('e-a-apolice')).trigger('click');
    await flushPromises();
    expect(guardarPdf).toHaveBeenCalledWith(7, ARQUIVO, { eApolice: true });
    expect(tela.emitted('guardado')).toHaveLength(1);
  });

  it('"Escolher outro PDF" lê o outro na hora', async () => {
    const lerPdf = vi.fn().mockRejectedValue(recusa('nao_e_apolice'));
    await abrir({ lerPdf });
    await mandar(tela, ARQUIVO);
    await mandar(tela, OUTRO);

    expect(lerPdf).toHaveBeenLastCalledWith(7, OUTRO);
  });

  it('a leitura que demora diz que continua lendo', async () => {
    vi.useFakeTimers();
    await abrir({ lerPdf: vi.fn(() => new Promise(() => {})) });
    await mandar(tela, ARQUIVO);
    expect(tela.text()).not.toContain('Ainda estou lendo');

    await vi.advanceTimersByTimeAsync(30 * 1000);
    expect(tela.text()).toContain(
      'Ainda estou lendo o PDF. Deixe esta janela aberta até eu terminar.'
    );
  });
});

describe('o seguro de outra corretora', () => {
  it('pergunta, abre os campos e "Ver PDF" continua à vista', async () => {
    tela = mount(EntradaDeFora, {
      attachTo: document.body,
      props: {
        pessoaId: 23,
        nome: 'Marina',
        fonte: {
          usaDemo: false,
          resumo: vi.fn().mockResolvedValue({ leituraDePdf: true }),
          arquivosDeFora: vi.fn().mockResolvedValue([
            {
              id: 31,
              nome: 'apolice.pdf',
              quando: 1,
              doCliente: true,
              url: '/arquivo/31',
            },
          ]),
          lerDeFora: vi
            .fn()
            .mockRejectedValue(
              Object.assign(recusa('nao_e_apolice'), { leituraId: 5 })
            ),
        },
      },
    });
    await flushPromises();
    await tela.find(marca('entrada-de-fora')).trigger('click');
    await flushPromises();
    await tela.find(marca('de-fora-arquivo')).trigger('click');
    await flushPromises();

    expect(tela.text()).toContain(PERGUNTA);
    expect(tela.find(marca('de-fora-responder')).exists()).toBe(false);

    await tela.find(marca('e-a-apolice')).trigger('click');
    await flushPromises();
    expect(tela.find(marca('de-fora-campos')).exists()).toBe(true);
    expect(tela.find(marca('ver-pdf-escolhido')).attributes('href')).toBe(
      '/arquivo/31'
    );
  });
});

describe('vários PDFs', () => {
  const item = extra => ({
    id: 3,
    posicao: 3,
    estado: 'recusado',
    faltam: [],
    confira: [],
    ...extra,
  });

  it('pergunta no próprio PDF e, dito que é, os campos abrem com o foco no primeiro', async () => {
    tela = mount(ItemDoPdf, {
      attachTo: document.body,
      props: { item: item(), arquivo: ARQUIVO },
    });
    expect(tela.text()).toContain(PERGUNTA);
    expect(tela.text()).toContain('apolice.pdf');
    expect(tela.find(marca('ver-pdf-escolhido')).exists()).toBe(true);

    await tela.find(marca('e-a-apolice')).trigger('click');
    expect(tela.emitted('mudar')).toEqual([[{ eApolice: true }]]);

    await tela.setProps({
      item: item({ estado: 'lido', faltam: ['seguradora', 'termina'] }),
    });
    await flushPromises();
    expect(tela.text()).not.toContain(PERGUNTA);
    expect(tela.text()).toContain('Preencha os dados do seguro.');
    expect(tela.element.scrollIntoView).toHaveBeenCalled();
    expect(tela.find(marca('ver-pdf-escolhido')).exists()).toBe(true);
    expect(document.activeElement.id).toContain('seguradora');
  });

  it('sem o arquivo desta página, o link não aparece', () => {
    tela = mount(ItemDoPdf, { props: { item: item() } });

    expect(tela.find(marca('ver-pdf-escolhido')).exists()).toBe(false);
  });
});
