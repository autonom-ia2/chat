import { h } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SeguroComAEquipeAPI from 'dashboard/api/seguroComAEquipe';
import SegurosAPI from 'dashboard/api/relacionamentosSeguros';
import { useAlert } from 'dashboard/composables';
import { ABRIR_MODELOS_DO_WHATSAPP } from 'dashboard/components-next/conversa-canal/pele';
import { emitter } from 'shared/helpers/mitt';
import SeguroComAEquipe from '../../components/carteira/equipe/SeguroComAEquipe.vue';
import { RELER_EM_MS, TENTAR_EM_MS } from '../../carteira/useSeguroComAEquipe';
import { erroHttp } from './apoio';

// A faixa do seguro na conversa (#4148), com o texto de verdade em pt_BR e o
// cliente de API de mentira: cada motivo com a frase e o botão dele, o que cada
// botão abre e manda, o "Desfazer", a releitura sozinha e o que falha. O
// diálogo do PDF e a gaveta têm teste próprio: aqui são pedaços de mentira.
const irPara = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push: irPara }) }));
const modelos = vi.fn();
const DA_LOJA = {
  'inboxes/getWhatsAppTemplates': modelos,
  // A regra de quem serve na conversa tem teste próprio (a da loja).
  'inboxes/getConversationWhatsAppTemplates': (...pedido) =>
    modelos(...pedido).filter(({ status }) => status === 'APPROVED'),
};
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: chave => ({
    value: DA_LOJA[chave] ?? { maximumFileUploadSize: 40 },
  }),
}));
const COMPLETA = { completa: { fotos: true, produtos: false } };
vi.mock(
  'dashboard/routes/dashboard/campaigns/modelos/conversa/useCompletaNaConversa',
  () => ({ useCompletaNaConversa: () => ({ opcoes: { value: COMPLETA } }) })
);
const criar = vi.hoisted(() => ({ pode: true, ir: vi.fn() }));
vi.mock(
  'dashboard/components-next/NovaConversa/useCriarMensagemPronta',
  () => ({
    useCriarMensagemPronta: () => ({
      podeCriar: criar.pode,
      irCriar: criar.ir,
    }),
  })
);
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/components-next/dialog/Dialog.vue', async () => ({
  default: (await import('./apoio')).DialogoFalso,
}));
vi.mock('dashboard/api/seguroComAEquipe', () => ({
  default: {
    ler: vi.fn(),
    agir: vi.fn(),
    clientes: vi.fn(),
    arquivos: vi.fn(),
  },
}));
vi.mock('dashboard/api/relacionamentosSeguros', () => ({
  default: { seguro: vi.fn(), guardarPdf: vi.fn(), linkDoPdf: vi.fn() },
}));

withFullI18n('pt_BR');

const CONVERSA = 41;
const SEGURO = {
  tipo: 'auto',
  ramoOriginal: null,
  seguradora: 'Seguradora Exemplo',
  bem: 'Carro Exemplo 2022',
};
const estadoDe = (motivo, mais = {}) => ({
  evento: 7,
  motivo,
  estado: 'pedindo',
  seguro: null,
  apoliceId: null,
  segurado: null,
  outroNome: false,
  outroDocumento: false,
  podeDesfazer: false,
  faltam: [],
  naoLeu: false,
  podeGuardar: true,
  foraDoPrazo: false,
  porModelo: true,
  chamado: false,
  ...mais,
});
const resposta = estado => ({ data: { seguroComAEquipe: estado } });

const abrirDialogo = vi.fn();
const DialogoAnexarPdf = {
  name: 'DialogoAnexarPdf',
  setup(_, { expose }) {
    expose({ abrir: abrirDialogo });
    return () => null;
  },
};
const GavetaDoSeguro = {
  name: 'GavetaDoSeguro',
  props: {
    apoliceId: { type: Number, default: null },
    podeEditar: { type: Boolean, default: false },
    voltar: { type: String, default: '' },
  },
  setup: props => () =>
    h('div', {
      'data-gaveta': props.apoliceId ?? '',
      'data-pode-editar': String(props.podeEditar),
    }),
};

const conversa = (mais = {}) => ({
  id: CONVERSA,
  inbox_id: 4,
  status: 'open',
  messages: [{ id: 1 }],
  meta: { sender: { name: 'Marcela Exemplo' }, assignee: { id: 3 } },
  ...mais,
});

let peca;
const montar = async (estado, daConversa = conversa()) => {
  SeguroComAEquipeAPI.ler.mockResolvedValue(resposta(estado));
  peca = mount(SeguroComAEquipe, {
    props: { conversa: daConversa },
    global: { stubs: { DialogoAnexarPdf, GavetaDoSeguro } },
  });
  await flushPromises();
  return peca;
};
// O toque logo depois de a faixa mudar é o segundo de quem toca duas vezes.
const depoisDoToqueRepetido = () => vi.advanceTimersByTimeAsync(1000);
const tocar = async seletor => {
  await depoisDoToqueRepetido();
  await peca.find(seletor).trigger('click');
  await flushPromises();
};
const faixa = () => peca.find('[data-seguro-com-a-equipe]');
const gaveta = () => peca.findComponent(GavetaDoSeguro);

beforeEach(() => {
  vi.useFakeTimers();
  vi.clearAllMocks();
  SeguroComAEquipeAPI.agir.mockResolvedValue(
    resposta(
      estadoDe('QUEM', { evento: 8, estado: 'pronto', podeDesfazer: true })
    )
  );
  modelos.mockReturnValue([{ name: 'retomar', status: 'APPROVED' }]);
  SeguroComAEquipeAPI.arquivos.mockResolvedValue({ data: { arquivos: [] } });
  SeguroComAEquipeAPI.clientes.mockResolvedValue({
    data: {
      haMais: false,
      clientes: [
        {
          id: 'pessoa:5',
          nome: 'Marcela Exemplo',
          foto: '',
          seguro: SEGURO,
          apoliceId: 12,
          empresa: false,
          faltaDocumento: false,
          finalDoDocumento: '0088',
        },
        {
          id: 'pessoa:6',
          nome: 'Marcela Outra',
          foto: '',
          seguro: SEGURO,
          empresa: false,
          faltaDocumento: true,
        },
      ],
    },
  });
});
afterEach(() => {
  peca?.unmount();
  vi.useRealTimers();
});

describe('o que a faixa diz', () => {
  it('sem nada para resolver, não existe', async () => {
    await montar(null);
    expect(faixa().exists()).toBe(false);
  });

  it.each([
    [
      'QUEM',
      'O agente precisa saber quem é este cliente para falar do seguro dele.',
      'Escolher o cliente',
    ],
    [
      'SEM_SEGURO',
      'O agente não achou o seguro atual de Marcela.',
      'Guardar o seguro',
    ],
    [
      'SEM_PDF',
      'O agente precisa do PDF deste seguro para responder a Marcela.',
      'Guardar o PDF',
    ],
    [
      'PDF_DIFERENTE',
      'O agente parou porque o PDF deste seguro está diferente do cadastro.',
      'Conferir o PDF',
    ],
    [
      'PDF_NAO_CONFIRMADO',
      'O cliente pediu a apólice. Este PDF é só deste seguro?',
      'Ver o PDF',
    ],
    [
      'PDF_DE_OUTRO',
      'O PDF guardado não é só deste seguro. Falta o certo para mandar para Marcela.',
      'Guardar o PDF certo',
    ],
    [
      'FALTA_DADO',
      'Falta pouco para guardar o seguro de Marcela.',
      'Completar',
    ],
  ])('%s: uma frase e um botão', async (motivo, frase, botao) => {
    await montar(estadoDe(motivo, { apoliceId: 12, seguro: SEGURO }));
    expect(faixa().text()).toContain(frase);
    expect(
      faixa()
        .findAll('button')
        .map(uma => uma.text())
    ).toEqual([botao]);
  });

  it('o contato que só tem o número não vira nome na frase', async () => {
    await montar(
      estadoDe('SEM_SEGURO'),
      conversa({ meta: { sender: { name: '+55 11 90000-0031' } } })
    );
    expect(faixa().text()).toContain('seguro atual de quem escreveu.');
  });
});

describe('Quem é este cliente?', () => {
  const escolher = async id => {
    await tocar('[data-resolver]');
    await peca.find(`[data-cliente="${id}"]`).trigger('change');
    await flushPromises();
  };
  const confirmar = async () => {
    await peca.find('[data-rodape-proprio]').trigger('submit');
    await flushPromises();
  };

  it('abre com os parecidos, e quem já tem CPF não digita nada', async () => {
    await montar(estadoDe('QUEM'));
    await escolher('pessoa:5');
    expect(SeguroComAEquipeAPI.clientes).toHaveBeenCalledWith(CONVERSA, '');
    // O ponto não fica solto no começo da linha: o espaço antes dele não quebra.
    expect(peca.text().replaceAll('\u00a0', ' ')).toContain(
      'Auto · Seguradora Exemplo · Carro Exemplo 2022'
    );
    expect(peca.find('[data-documento]').exists()).toBe(false);
    // Para ninguém confirmar a pessoa errada, sem mostrar o número.
    expect(
      peca.findAll('[data-final-do-documento]').map(final => final.text())
    ).toEqual(['CPF com final 0088']);

    await confirmar();
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'cliente',
      evento: 7,
      cliente: 'pessoa:5',
      documento: '',
      visto: 12,
    });
    expect(peca.find('[data-quem-e-o-cliente]').exists()).toBe(false);
    expect(faixa().text()).toContain(
      'Pronto! O agente já vai responder a Marcela.'
    );
  });

  it('o CPF que só o cliente disse vem no alto, e não na ficha de ninguém', async () => {
    const { data } = await SeguroComAEquipeAPI.clientes();
    SeguroComAEquipeAPI.clientes.mockResolvedValue({
      data: {
        ...data,
        clientes: [{ ...data.clientes[0], soDaConversa: true }],
      },
    });
    await montar(estadoDe('QUEM'));
    await tocar('[data-resolver]');
    expect(peca.find('[data-final-do-documento]').text()).toBe(
      'Sem CPF no cadastro'
    );
    expect(peca.find('legend').text()).toBe(
      'Pode ser um destes. O cliente mandou o CPF com final 0088.'
    );
  });

  it('com alguém abaixo do corte, o pé da lista leva até ele antes de oferecer guardar', async () => {
    const altura = (nome, valor) =>
      vi.spyOn(HTMLElement.prototype, nome, 'get').mockReturnValue(valor);
    const medidas = [altura('scrollHeight', 500), altura('clientHeight', 300)];
    vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(
      function medir() {
        const linha = this.querySelector('[data-cliente="pessoa:6"]');
        return this.tagName === 'LI' && linha
          ? { top: 290, bottom: 500 }
          : { top: 0, bottom: 300 };
      }
    );
    await montar(estadoDe('QUEM'));
    await tocar('[data-resolver]');
    expect(peca.find('[data-nenhum]').exists()).toBe(false);
    const lista = peca.find('[data-quem-e-o-cliente] ul');
    lista.element.scrollBy = vi.fn();
    await tocar('[data-ver-mais]');
    expect(lista.element.scrollBy).toHaveBeenCalledWith({ top: 290 });

    lista.element.scrollTop = 200;
    await lista.trigger('scroll');
    expect(peca.find('[data-ver-mais]').exists()).toBe(false);
    // O segundo toque de quem tocou duas vezes não cai no botão novo.
    await peca.find('[data-nenhum]').trigger('click');
    expect(peca.find('[data-quem-e-o-cliente]').exists()).toBe(true);
    medidas.forEach(medida => medida.mockRestore());
    Element.prototype.getBoundingClientRect.mockRestore();
  });

  it('a busca refeita troca o seguro à vista, e a escolha vai com ele', async () => {
    await montar(estadoDe('QUEM'));
    await escolher('pessoa:5');
    const { data } = await SeguroComAEquipeAPI.clientes();
    SeguroComAEquipeAPI.clientes.mockResolvedValue({
      data: { ...data, clientes: [{ ...data.clientes[0], apoliceId: 99 }] },
    });
    peca
      .findComponent({ name: 'CampoDeBusca' })
      .vm.$emit('update:modelValue', 'Marcela');
    await flushPromises();
    await confirmar();
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1]).toMatchObject({
      cliente: 'pessoa:5',
      visto: 99,
    });
  });

  it('o CPF errado fica no campo, com a frase, e corrigido resolve', async () => {
    await montar(estadoDe('QUEM'));
    await escolher('pessoa:6');
    SeguroComAEquipeAPI.agir.mockRejectedValueOnce(
      erroHttp(422, { error: 'documento_invalido' })
    );
    const campo = peca.find('[data-documento]');
    await campo.setValue('10020030000');
    await confirmar();
    expect(peca.text()).toContain('Esse CPF tem um número errado.');
    expect(useAlert).not.toHaveBeenCalled();

    await campo.setValue('10020030088');
    expect(peca.text()).not.toContain('Esse CPF tem um número errado.');
    await confirmar();
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1].documento).toBe(
      '100.200.300-88'
    );
  });

  it('quem não está na carteira ganha o seguro ali mesmo', async () => {
    await montar(estadoDe('QUEM'));
    await tocar('[data-resolver]');
    await peca.find('[data-nenhum]').trigger('click');
    await flushPromises();
    expect(peca.find('[data-quem-e-o-cliente]').exists()).toBe(false);
    expect(peca.find('[data-guardar-o-seguro]').attributes('data-etapa')).toBe(
      'escolher'
    );
  });

  it('a conta que não lê PDF não oferece guardar', async () => {
    await montar(estadoDe('QUEM', { podeGuardar: false }));
    await tocar('[data-resolver]');
    expect(peca.find('[data-nenhum]').exists()).toBe(false);
  });
});

describe('Este seguro é dele?', () => {
  const DELE = { apoliceId: 12, seguro: SEGURO };

  it('sem saber o nome do segurado, primeiro vê; só fechar o seguro libera a resposta', async () => {
    await montar(estadoDe('CONFERIR', DELE));
    expect(peca.find('[data-resolver]').text()).toBe('Ver o seguro');
    expect(peca.find('[data-nao-e]').exists()).toBe(false);

    await tocar('[data-resolver]');
    expect(gaveta().props()).toMatchObject({
      apoliceId: 12,
      podeEditar: false,
      voltar: 'Voltar e responder',
    });
    expect(peca.find('[data-nao-e]').exists()).toBe(false);

    // Fechou antes de o seguro abrir, ou com erro: não viu nada.
    gaveta().vm.$emit('fechar');
    await flushPromises();
    expect(peca.find('[data-resolver]').text()).toBe('Ver o seguro');

    await tocar('[data-resolver]');
    SegurosAPI.seguro.mockResolvedValue({
      data: { id: 12, segurado: { tipo: 'pessoa', id: 5, nome: 'Marcela' } },
    });
    // O nome da ficha é a dúvida, e não a resposta.
    expect((await gaveta().vm.$attrs.fonte.seguro(12)).segurado.nome).toBe(
      'O nome do segurado não veio neste seguro.'
    );
    gaveta().vm.$emit('fechar');
    await flushPromises();
    expect(peca.find('[data-resolver]').text()).toBe('É de Marcela');
    // O segundo toque de quem fechou com dois não confirma nada.
    await peca.find('[data-resolver]').trigger('click');
    expect(SeguroComAEquipeAPI.agir).not.toHaveBeenCalled();

    await tocar('[data-resolver]');
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'confirmar',
      evento: 7,
    });
  });

  it('com o nome, responde direto; "Não é" também', async () => {
    await montar(
      estadoDe('CONFERIR', {
        ...DELE,
        segurado: 'João Exemplo',
        outroNome: true,
      })
    );
    expect(faixa().text()).toContain('No nome de João Exemplo');
    await tocar('[data-nao-e]');
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1].acao).toBe('nao_e');
  });

  it('o mesmo nome com outro CPF é dito, e nenhuma resposta chama mais', async () => {
    await montar(
      estadoDe('CONFERIR', {
        seguro: SEGURO,
        segurado: 'Marcela Exemplo',
        outroDocumento: true,
      })
    );
    expect(faixa().text()).toContain(
      'No nome de Marcela Exemplo, com outro CPF'
    );
    expect(peca.find('[data-resolver]').classes()).toContain(
      '!outline-n-slate-7'
    );
  });

  it('o que só foi lido do PDF não tem seguro para abrir', async () => {
    await montar(estadoDe('CONFERIR', { seguro: SEGURO }));
    expect(peca.find('[data-resolver]').text()).toBe('É de Marcela');
    expect(peca.find('[data-ver-de-novo]').exists()).toBe(false);
  });
});

describe('Guardar o seguro', () => {
  it('manda o PDF da conversa, espera a leitura e fecha quando acaba', async () => {
    SeguroComAEquipeAPI.arquivos.mockResolvedValue({
      data: {
        arquivos: [
          { id: 91, nome: 'apolice.pdf', quando: 1790000000, doCliente: true },
        ],
      },
    });
    await montar(estadoDe('SEM_SEGURO'));
    await tocar('[data-resolver]');
    SeguroComAEquipeAPI.agir.mockResolvedValueOnce(
      resposta(
        estadoDe('SEM_SEGURO', {
          evento: 8,
          estado: 'lendo',
          podeDesfazer: true,
        })
      )
    );
    await peca.find('[data-pdf="91"]').trigger('click');
    await flushPromises();
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'ler',
      evento: 7,
      anexoId: 91,
    });
    expect(peca.find('[data-guardar-o-seguro]').attributes('data-etapa')).toBe(
      'lendo'
    );

    SeguroComAEquipeAPI.ler.mockResolvedValue(
      resposta(estadoDe('SEM_SEGURO', { evento: 9, estado: 'pronto' }))
    );
    await vi.advanceTimersByTimeAsync(RELER_EM_MS);
    await flushPromises();
    expect(peca.find('[data-guardar-o-seguro]').exists()).toBe(false);
    expect(faixa().attributes('data-estado')).toBe('pronto');
  });

  it('o PDF que não deu para ler é dito na faixa, com a janela já fechada', async () => {
    await montar(estadoDe('SEM_SEGURO', { naoLeu: true }));
    expect(faixa().text()).toContain('Não consegui ler esse PDF.');
    expect(peca.find('[data-resolver]').text()).toBe('Escolher outro PDF');
  });

  it('só o que faltou no PDF vira pergunta', async () => {
    await montar(estadoDe('FALTA_DADO', { faltam: ['seguradora'] }));
    await tocar('[data-resolver]');
    expect(peca.findAll('[data-campo]')).toHaveLength(1);
    await peca.find('[data-campo="seguradora"]').setValue('Seguradora Exemplo');
    peca
      .findAllComponents({ name: 'DialogoFalso' })
      .forEach(dialogo => dialogo.vm.$emit('confirm'));
    await flushPromises();
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'completar',
      evento: 7,
      campos: { seguradora: 'Seguradora Exemplo' },
    });
  });
});

describe('o PDF do seguro que já está na carteira', () => {
  it('guardado, avisa com o passo de quando a pessoa começou', async () => {
    SegurosAPI.seguro.mockResolvedValue({ data: { id: 12 } });
    await montar(estadoDe('SEM_PDF', { apoliceId: 12, seguro: SEGURO }));
    await tocar('[data-resolver]');
    expect(abrirDialogo).toHaveBeenCalledOnce();

    // Uma mensagem nova fez a faixa reler no meio, e o motivo já não valia.
    SeguroComAEquipeAPI.ler.mockResolvedValue(resposta(null));
    await peca.setProps({ conversa: conversa({ messages: [{ id: 2 }] }) });
    await flushPromises();
    peca.findComponent(DialogoAnexarPdf).vm.$emit('guardado');
    await flushPromises();
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'pronto',
      evento: 7,
    });
  });

  const comPdfNaConversa = async () => {
    SeguroComAEquipeAPI.arquivos.mockResolvedValue({
      data: {
        arquivos: [
          { id: 9, nome: 'apolice.pdf', quando: 1790000000, doCliente: true },
        ],
      },
    });
    await montar(estadoDe('SEM_PDF', { apoliceId: 12, seguro: SEGURO }));
    await tocar('[data-resolver]');
  };
  const janela = () => peca.find('[data-guardar-o-seguro]');

  it('o que o cliente mandou é um toque, sem baixar nem enviar de novo', async () => {
    await comPdfNaConversa();
    expect(abrirDialogo).not.toHaveBeenCalled();
    expect(janela().text()).toContain('Guardar o PDF do seguro');
    await tocar('[data-pdf="9"]');
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'anexar',
      evento: 7,
      anexoId: 9,
    });
    expect(janela().exists()).toBe(false);
  });

  it('a pergunta que acabou enquanto os PDFs vinham não abre janela nenhuma', async () => {
    let chegaram;
    SeguroComAEquipeAPI.arquivos.mockReturnValue(
      new Promise(resolver => {
        chegaram = resolver;
      })
    );
    await montar(estadoDe('SEM_PDF', { apoliceId: 12, seguro: SEGURO }));
    await tocar('[data-resolver]');
    SeguroComAEquipeAPI.ler.mockResolvedValue(resposta(null));
    await peca.setProps({ conversa: conversa({ status: 'resolved' }) });
    await flushPromises();
    chegaram({ data: { arquivos: [{ id: 9, nome: 'a.pdf', quando: 1 }] } });
    await flushPromises();
    expect(janela().exists()).toBe(false);
    expect(abrirDialogo).not.toHaveBeenCalled();
  });

  it('o do aparelho é guardado no seguro, e a janela diz que está guardando', async () => {
    await comPdfNaConversa();
    let guardou;
    SegurosAPI.guardarPdf.mockReturnValue(
      new Promise(resolver => {
        guardou = resolver;
      })
    );
    const arquivo = new File(['%PDF-1.4'], 'a.pdf', {
      type: 'application/pdf',
    });
    peca.findComponent({ name: 'EscolherPdf' }).vm.$emit('arquivo', arquivo);
    await flushPromises();
    expect(SegurosAPI.guardarPdf).toHaveBeenCalledWith(12, arquivo);
    expect(janela().attributes('data-etapa')).toBe('guardando');
    guardou({ data: { id: 12 } });
    await flushPromises();
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'pronto',
      evento: 7,
    });
    expect(janela().exists()).toBe(false);
  });

  it('diferente do cadastro: fechar sem mexer não manda nada; conferido, manda', async () => {
    await montar(estadoDe('PDF_DIFERENTE', { apoliceId: 12, seguro: SEGURO }));
    await tocar('[data-resolver]');
    expect(gaveta().props('podeEditar')).toBe(true);
    gaveta().vm.$emit('fechar');
    await flushPromises();
    expect(SeguroComAEquipeAPI.agir).not.toHaveBeenCalled();

    await tocar('[data-resolver]');
    gaveta().vm.$emit('mudou');
    gaveta().vm.$emit('fechar');
    await flushPromises();
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1].acao).toBe('pronto');
  });
});

describe('Este PDF é só deste seguro?', () => {
  const NAO_CONFIRMADO = { apoliceId: 12, seguro: SEGURO, pdf: 70 };
  const aba = { opener: null, location: { replace: vi.fn() }, close: vi.fn() };
  beforeEach(() => {
    vi.spyOn(window, 'open').mockReturnValue(aba);
    SegurosAPI.linkDoPdf.mockResolvedValue({ data: { url: 'https://pdf' } });
  });

  it('abre o PDF antes, e a resposta vai com o arquivo que a pessoa viu', async () => {
    await montar(estadoDe('PDF_NAO_CONFIRMADO', NAO_CONFIRMADO));
    expect(peca.find('[data-nao-e]').exists()).toBe(false);
    await tocar('[data-resolver]');
    expect(SegurosAPI.linkDoPdf).toHaveBeenCalledWith(12);
    expect(aba.location.replace).toHaveBeenCalledOnce();
    expect(peca.find('[data-resolver]').text()).toBe('É só deste seguro');
    expect(peca.find('[data-ver-de-novo]').text()).toBe('Ver o PDF');

    await tocar('[data-resolver]');
    expect(SeguroComAEquipeAPI.agir).toHaveBeenCalledWith(CONVERSA, {
      acao: 'confirmar',
      evento: 7,
      visto: 70,
    });
    SeguroComAEquipeAPI.ler.mockResolvedValue(
      resposta(
        estadoDe('PDF_NAO_CONFIRMADO', { ...NAO_CONFIRMADO, estado: 'pronto' })
      )
    );
    await peca.setProps({ conversa: conversa({ messages: [{ id: 2 }] }) });
    await flushPromises();
    expect(faixa().text()).toContain(
      'Pronto! O agente já vai mandar a apólice para Marcela.'
    );
  });

  it('o PDF que não abriu, e o que entrou no lugar dele, ainda não foram vistos', async () => {
    await montar(estadoDe('PDF_NAO_CONFIRMADO', NAO_CONFIRMADO));
    SegurosAPI.linkDoPdf.mockRejectedValueOnce(new Error('caiu'));
    await tocar('[data-resolver]');
    expect(useAlert).toHaveBeenCalledOnce();
    expect(peca.find('[data-resolver]').text()).toBe('Ver o PDF');

    await tocar('[data-resolver]');
    expect(peca.find('[data-resolver]').text()).toBe('É só deste seguro');
    SeguroComAEquipeAPI.ler.mockResolvedValue(
      resposta(estadoDe('PDF_NAO_CONFIRMADO', { ...NAO_CONFIRMADO, pdf: 71 }))
    );
    await peca.setProps({ conversa: conversa({ messages: [{ id: 2 }] }) });
    await flushPromises();
    expect(peca.find('[data-resolver]').text()).toBe('Ver o PDF');
  });

  it('"Não é" pede o certo, e um toque no que o cliente mandou resolve', async () => {
    await montar(estadoDe('PDF_NAO_CONFIRMADO', NAO_CONFIRMADO));
    await tocar('[data-resolver]');
    SeguroComAEquipeAPI.agir.mockResolvedValueOnce(
      resposta(
        estadoDe('PDF_DE_OUTRO', {
          evento: 8,
          apoliceId: 12,
          seguro: SEGURO,
          podeDesfazer: true,
        })
      )
    );
    await tocar('[data-nao-e]');
    SeguroComAEquipeAPI.arquivos.mockResolvedValue({
      data: { arquivos: [{ id: 9, nome: 'apolice.pdf', quando: 1790000000 }] },
    });
    await tocar('[data-resolver]');
    await tocar('[data-pdf="9"]');
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1]).toEqual({
      acao: 'anexar',
      evento: 8,
      anexoId: 9,
    });
  });
});

describe('de dentro da gaveta', () => {
  it('a apólice nova do PDF abre no lugar, e fechar avisa o servidor', async () => {
    await montar(estadoDe('PDF_DIFERENTE', { apoliceId: 12, seguro: SEGURO }));
    await tocar('[data-resolver]');
    gaveta().vm.$emit('abrirSeguro', 13);
    await flushPromises();
    expect(gaveta().props('apoliceId')).toBe(13);
    gaveta().vm.$emit('fechar');
    await flushPromises();
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1]).toEqual({
      acao: 'pronto',
      evento: 7,
    });
  });

  it('"Abrir a ficha" leva à pessoa, com este seguro', async () => {
    await montar(estadoDe('PDF_DIFERENTE', { apoliceId: 12, seguro: SEGURO }));
    await tocar('[data-resolver]');
    gaveta().vm.$emit('abrirSegurado', { tipo: 'pessoa', id: 5 });
    expect(irPara).toHaveBeenCalledWith({
      name: 'relacionamentos_pessoa',
      params: { contactId: 5 },
      query: { apolice: '12' },
    });
  });
});

describe('depois das 24 horas do WhatsApp', () => {
  const fora = (motivo, mais) =>
    estadoDe(motivo, { foraDoPrazo: true, ...mais });
  const cuida = () => peca.emitted('cuidaDoPrazo').at(-1)[0];

  it('antes do toque, já diz que depois é chamar de novo', async () => {
    await montar(fora('QUEM'));
    expect(peca.find('[data-depois]').text()).toBe(
      'Já passaram 24 horas. Depois, falta chamar Marcela.'
    );
    expect(peca.find('[data-resolver]').text()).toBe('Escolher o cliente');
    expect(cuida()).toBe(true);
  });

  it('resolvido, não promete resposta: um botão, que abre os modelos', async () => {
    const abrir = vi.fn();
    emitter.on(ABRIR_MODELOS_DO_WHATSAPP, abrir);
    await montar(fora('QUEM', { estado: 'esperando' }));
    expect(faixa().text()).toContain('Resolvido! Agora chame Marcela.');
    expect(faixa().text()).not.toContain('já vai');
    expect(faixa().findAll('button')).toHaveLength(1);
    expect(modelos).toHaveBeenCalledWith(4, COMPLETA);
    await tocar('[data-resolver]');
    expect(abrir).toHaveBeenCalledTimes(1);
    emitter.off(ABRIR_MODELOS_DO_WHATSAPP, abrir);
  });

  it('com o modelo enviado, só espera, e ninguém pede outro', async () => {
    await montar(fora('QUEM', { estado: 'esperando', chamado: true }));
    expect(faixa().text()).toContain('Pronto, está resolvido!');
    expect(peca.find('[data-depois]').text()).toBe(
      'Quando Marcela responder, o agente continua.'
    );
    expect(faixa().findAll('button')).toHaveLength(0);
    expect(cuida()).toBe(true);
  });

  it('quando o agente não consegue, o aviso da conversa volta', async () => {
    await montar(fora('QUEM', { estado: 'falhou' }));
    expect(peca.find('[data-depois]').exists()).toBe(false);
    expect(cuida()).toBe(false);
  });

  it('enquanto o PDF é lido, só diz isso', async () => {
    await montar(fora('SEM_PDF', { estado: 'lendo' }));
    expect(faixa().text()).toBe(
      'O agente está lendo o PDF. Pode levar alguns minutos.'
    );
  });

  it('na caixa sem modelo, leva a criar o primeiro', async () => {
    modelos.mockReturnValue([]);
    await montar(fora('QUEM', { estado: 'esperando' }));
    expect(faixa().text()).toContain('Resolvido! Agora falta um modelo.');
    expect(faixa().findAll('button')).toHaveLength(1);
    expect(peca.find('[data-resolver]').text()).toBe('Criar modelo');
    await tocar('[data-resolver]');
    expect(criar.ir).toHaveBeenCalledWith(4);
  });

  it('o modelo em análise ainda não chama ninguém, e não se pede outro', async () => {
    modelos.mockReturnValue([
      { status: 'REJECTED', components: [] },
      { status: 'PENDING', components: [{ type: 'BODY', text: 'Oi' }] },
    ]);
    await montar(fora('QUEM', { estado: 'esperando' }));
    expect(faixa().text()).toContain('Resolvido! O modelo está em análise.');
    expect(peca.find('[data-depois]').text()).toBe(
      'Quando o WhatsApp aprovar, você chama Marcela por aqui.'
    );
    expect(faixa().findAll('button')).toHaveLength(0);
  });

  it('recusado, ou em análise que não serve na conversa: leva a criar outro', async () => {
    modelos.mockReturnValue([
      { status: 'REJECTED', components: [] },
      {
        status: 'PENDING',
        components: [{ type: 'BUTTONS', buttons: [{ type: 'CATALOG' }] }],
      },
    ]);
    await montar(fora('QUEM', { estado: 'esperando' }));
    expect(peca.find('[data-resolver]').text()).toBe('Criar modelo');
  });

  it('quem não pode criar modelo lê a quem pedir', async () => {
    modelos.mockReturnValue([]);
    criar.pode = false;
    await montar(fora('QUEM', { estado: 'esperando' }));
    criar.pode = true;
    expect(faixa().findAll('button')).toHaveLength(0);
    expect(peca.find('[data-a-quem-pedir]').text()).toBe(
      'Peça um modelo a quem cuida da conta.'
    );
  });

  it('relê só enquanto o "Desfazer" vale', async () => {
    await montar(fora('QUEM', { estado: 'esperando', podeDesfazer: true }));
    expect(peca.find('[data-desfazer]').exists()).toBe(true);
    SeguroComAEquipeAPI.ler.mockResolvedValue(
      resposta(fora('QUEM', { estado: 'esperando' }))
    );
    await vi.advanceTimersByTimeAsync(RELER_EM_MS);
    expect(peca.find('[data-desfazer]').exists()).toBe(false);
    const vezes = SeguroComAEquipeAPI.ler.mock.calls.length;
    await vi.advanceTimersByTimeAsync(RELER_EM_MS * 3);
    expect(SeguroComAEquipeAPI.ler).toHaveBeenCalledTimes(vezes);
  });

  it('a resposta que o canal não entregou faz a faixa reler', async () => {
    await montar(null, conversa({ messages: [{ id: 1 }, { id: 2 }] }));
    SeguroComAEquipeAPI.ler.mockResolvedValue(
      resposta(estadoDe('QUEM', { estado: 'falhou' }))
    );
    await peca.setProps({
      conversa: conversa({
        messages: [{ id: 1, status: 'failed' }, { id: 2 }],
      }),
    });
    await flushPromises();
    expect(faixa().attributes('data-estado')).toBe('falhou');
  });
});

describe('depois do toque', () => {
  it('"Desfazer" volta à pergunta, e a releitura para', async () => {
    await montar(
      estadoDe('QUEM', { evento: 8, estado: 'pronto', podeDesfazer: true })
    );
    SeguroComAEquipeAPI.agir.mockResolvedValue(
      resposta(estadoDe('QUEM', { evento: 9 }))
    );
    await tocar('[data-desfazer]');
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1]).toEqual({
      acao: 'desfazer',
      evento: 8,
    });
    expect(peca.find('[data-resolver]').text()).toBe('Escolher o cliente');

    SeguroComAEquipeAPI.ler.mockClear();
    await vi.advanceTimersByTimeAsync(RELER_EM_MS * 3);
    expect(SeguroComAEquipeAPI.ler).not.toHaveBeenCalled();
  });

  it('relê sozinha até o agente responder, mesmo se uma leitura cair', async () => {
    await montar(estadoDe('QUEM', { estado: 'pronto' }));
    SeguroComAEquipeAPI.ler.mockRejectedValueOnce(new Error('caiu'));
    await vi.advanceTimersByTimeAsync(RELER_EM_MS);
    expect(faixa().exists()).toBe(true);
    SeguroComAEquipeAPI.ler.mockResolvedValue(resposta(null));
    await vi.advanceTimersByTimeAsync(RELER_EM_MS);
    await flushPromises();
    expect(faixa().exists()).toBe(false);
  });

  it('a resposta parcial deixa com a pessoa o que falta, com a pergunta', async () => {
    await montar(
      estadoDe('SEM_PDF', { estado: 'falta', pergunta: 'Cobre vidro?' })
    );
    expect(faixa().text()).toBe(
      'Falta você responder a Marcela.A pergunta: “Cobre vidro?”' +
        'O agente não achou tudo e avisou que a equipe confirma.'
    );
    expect(peca.find('[data-resolver]').exists()).toBe(false);
  });

  it('quando o agente não consegue, tenta de novo', async () => {
    await montar(
      estadoDe('QUEM', { estado: 'falhou', pergunta: 'Cobre vidro?' })
    );
    expect(peca.find('[data-pergunta]').text()).toContain('“Cobre vidro?”');
    expect(faixa().text()).toContain(
      'O agente não conseguiu responder a Marcela.'
    );
    await tocar('[data-resolver]');
    expect(SeguroComAEquipeAPI.agir.mock.lastCall[1].acao).toBe('tentar');
  });

  it('outra pessoa já resolveu: mostra como ficou, sem erro', async () => {
    await montar(estadoDe('CONFERIR', { segurado: 'Marcela', apoliceId: 12 }));
    SeguroComAEquipeAPI.agir.mockRejectedValue(
      erroHttp(422, { error: 'mudou' })
    );
    SeguroComAEquipeAPI.ler.mockResolvedValue(resposta(null));
    await tocar('[data-resolver]');
    expect(faixa().exists()).toBe(false);
    expect(useAlert).not.toHaveBeenCalled();
  });

  it('se o "Desfazer" cai, a faixa continua relendo', async () => {
    await montar(estadoDe('QUEM', { estado: 'pronto', podeDesfazer: true }));
    let cair;
    SeguroComAEquipeAPI.agir.mockReturnValue(
      new Promise((_, recusar) => {
        cair = recusar;
      })
    );
    await tocar('[data-desfazer]');
    await vi.advanceTimersByTimeAsync(RELER_EM_MS * 2);
    cair(new Error('caiu'));
    await flushPromises();
    SeguroComAEquipeAPI.ler.mockResolvedValue(resposta(null));
    await vi.advanceTimersByTimeAsync(RELER_EM_MS);
    await flushPromises();
    expect(faixa().exists()).toBe(false);
  });

  it('a primeira leitura que cai é tentada de novo; a recusada, não', async () => {
    SeguroComAEquipeAPI.ler.mockRejectedValueOnce(new Error('caiu'));
    SeguroComAEquipeAPI.ler.mockResolvedValue(resposta(estadoDe('QUEM')));
    peca = mount(SeguroComAEquipe, {
      props: { conversa: conversa() },
      global: { stubs: { DialogoAnexarPdf, GavetaDoSeguro } },
    });
    await flushPromises();
    expect(faixa().exists()).toBe(false);
    await vi.advanceTimersByTimeAsync(TENTAR_EM_MS);
    await flushPromises();
    expect(faixa().exists()).toBe(true);

    vi.clearAllMocks();
    SeguroComAEquipeAPI.ler.mockRejectedValue(erroHttp(404, {}));
    peca = mount(SeguroComAEquipe, {
      props: { conversa: conversa() },
      global: { stubs: { DialogoAnexarPdf, GavetaDoSeguro } },
    });
    await flushPromises();
    await vi.advanceTimersByTimeAsync(TENTAR_EM_MS * 2);
    expect(SeguroComAEquipeAPI.ler).toHaveBeenCalledOnce();
  });

  it('a conexão que cai diz o que houve, e o botão continua ali', async () => {
    await montar(estadoDe('CONFERIR', { segurado: 'Marcela', apoliceId: 12 }));
    SeguroComAEquipeAPI.agir.mockRejectedValue(new Error('caiu'));
    await tocar('[data-resolver]');
    expect(useAlert).toHaveBeenCalledOnce();
    expect(peca.find('[data-resolver]').attributes('disabled')).toBeUndefined();
  });
});

// #4147 — Instagram, Messenger e QR Code também têm prazo, e nenhum tem modelo.
describe('passado o prazo, fora do WhatsApp oficial', () => {
  const fora = (motivo, mais) =>
    estadoDe(motivo, { foraDoPrazo: true, porModelo: false, ...mais });
  const cuida = () => peca.emitted('cuidaDoPrazo').at(-1)[0];

  it('resolvido, só diz que o agente responde quando o cliente escrever', async () => {
    modelos.mockReturnValue([]);
    await montar(fora('QUEM', { estado: 'esperando' }));
    expect(faixa().text()).toContain('Pronto, sua parte está feita!');
    expect(peca.find('[data-depois]').text()).toBe(
      'O agente responde quando Marcela escrever de novo.'
    );
    expect(cuida()).toBe(true);
    expect(faixa().text()).not.toContain('WhatsApp');
    expect(faixa().text()).not.toContain('modelo');
    expect(faixa().findAll('button')).toHaveLength(0);
  });

  it('antes do toque, a faixa já diz quando o agente responde, no lugar do aviso do prazo', async () => {
    await montar(fora('QUEM'));
    expect(peca.find('[data-depois]').text()).toBe(
      'O agente responde quando Marcela escrever de novo.'
    );
    expect(peca.find('[data-resolver]').text()).toBe('Escolher o cliente');
    expect(cuida()).toBe(true);
  });

  it('quando o agente não consegue, não manda responder o que o canal não aceita', async () => {
    await montar(fora('QUEM', { estado: 'falhou' }));
    expect(faixa().text()).toContain(
      'O agente não conseguiu responder a Marcela.'
    );
    expect(faixa().text()).not.toContain('responda você');
    expect(peca.find('[data-depois]').text()).toBe(
      'O agente responde quando Marcela escrever de novo.'
    );
    expect(cuida()).toBe(true);
  });

  it('quando falta a pessoa responder, e ela ainda pode, diz por quê', async () => {
    await montar(
      fora('SEM_PDF', { estado: 'falta', pergunta: 'Cobre vidro?' }),
      conversa({ can_reply: true })
    );
    expect(faixa().text()).toContain('Falta você responder a Marcela.');
    expect(faixa().text()).toContain('Cobre vidro?');
    expect(peca.find('[data-depois]').text()).toBe(
      'O agente não achou tudo e avisou que a equipe confirma.'
    );
  });

  it('quando nem a pessoa pode responder, diz quando dá, no lugar do aviso do prazo', async () => {
    await montar(
      fora('SEM_PDF', { estado: 'falta', pergunta: 'Cobre vidro?' }),
      conversa({ can_reply: false })
    );
    expect(faixa().text()).toContain('Falta você responder a Marcela.');
    expect(faixa().text()).toContain('Cobre vidro?');
    expect(peca.find('[data-depois]').text()).toBe(
      'Você responde quando Marcela escrever de novo.'
    );
    expect(cuida()).toBe(true);
  });

  it('enquanto o PDF é lido, não promete a resposta', async () => {
    await montar(fora('SEM_PDF', { estado: 'lendo' }));
    expect(faixa().text()).toBe(
      'O agente está lendo o PDF. Pode levar alguns minutos.'
    );
  });
});
