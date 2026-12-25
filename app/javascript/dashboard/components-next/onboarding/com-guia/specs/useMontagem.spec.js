import { defineComponent, h } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import { useMontagem } from '../useMontagem';

vi.mock('dashboard/api/primeirosPassos', () => ({
  foraDoAr: erro => Boolean(erro.isAxiosError),
  default: { get: vi.fn(), pedir: vi.fn(), recusar: vi.fn() },
}));

const EMPRESA = { nome: 'Pneus Sul', atividade: 'Loja de pneus' };
const MONTADO = {
  funil: { etapas: ['Pediu preço', 'Pago'] },
  etiquetas: [{ id: 1, nome: 'Urgente' }],
  horario: { do_site: true, dias: [] },
  agente: { id: 7, nome: 'Duda' },
};
const FALAS = [{ pergunta: 'Tem pneu?', resposta: 'Temos!' }];

describe('useMontagem', () => {
  const aoDesistir = vi.fn();
  let respostas;
  let montagem;
  let wrapper;

  const abrir = async (conexao = {}) => {
    wrapper = mount(
      defineComponent({
        setup() {
          montagem = useMontagem({ aoDesistir, ...conexao });
          return () => h('div');
        },
      })
    );
    montagem.comecar();
    await flushPromises();
  };
  const cenasAte = async (quantas, cenas = [montagem.cena.value]) => {
    if (cenas.length === quantas) return cenas;
    await montagem.seguir();
    return cenasAte(quantas, [...cenas, montagem.cena.value]);
  };

  beforeEach(() => {
    vi.clearAllMocks();
    respostas = {
      empresa: { situacao: 'clara', achadas: [EMPRESA] },
      montar: { empresa: EMPRESA, montado: MONTADO },
      ensaiar: { falas: FALAS },
    };
    PrimeirosPassosAPI.get.mockResolvedValue({
      data: { empresa: null, montado: null },
    });
    PrimeirosPassosAPI.recusar.mockResolvedValue({});
    PrimeirosPassosAPI.pedir.mockImplementation(async etapa => {
      if (respostas[etapa] instanceof Error) throw respostas[etapa];
      return respostas[etapa];
    });
  });
  afterEach(() => wrapper.unmount());

  it('chega sabendo a empresa e passa pelas cenas até ficar montada', async () => {
    await abrir();

    expect(await cenasAte(5)).toEqual([
      'empresa',
      'funil',
      'loja',
      'agente',
      'montado',
    ]);
    expect(montagem.andaSozinha.value).toBe(false);
  });

  it('pula a cena que não tem o que mostrar', async () => {
    respostas.montar = { montado: { ...MONTADO, funil: null } };
    respostas.ensaiar = { falas: [] };
    await abrir();

    expect(await cenasAte(3)).toEqual(['empresa', 'loja', 'montado']);
  });

  it('fica onde está quando a pessoa tocou na tela durante a espera', async () => {
    await abrir();
    await montagem.seguir(() => false);

    expect(montagem.cena.value).toBe('empresa');
  });

  it('com dúvida, faz uma pergunta só e segue com a que ela escolher', async () => {
    const outra = { nome: 'Pneus Sul', cidade: 'Londrina' };
    respostas.empresa = { situacao: 'duvida', achadas: [EMPRESA, outra] };
    await abrir();
    expect(montagem.cena.value).toBe('duvida');

    respostas.empresa = { situacao: 'clara', achadas: [EMPRESA] };
    montagem.escolher(1);
    expect(montagem.cena.value).toBe('empresa');
    expect(montagem.empresa.value).toEqual(outra);
    await flushPromises();

    expect(PrimeirosPassosAPI.pedir).toHaveBeenCalledWith(
      'empresa',
      { candidata: 1 },
      expect.anything()
    );
    await montagem.seguir();
    expect(montagem.cena.value).toBe('funil');
  });

  it('sem achar nada, monta com o que a pessoa contar', async () => {
    respostas.empresa = { situacao: 'nada', achadas: [] };
    await abrir();
    expect(montagem.cena.value).toBe('nada');

    respostas.empresa = { situacao: 'clara', achadas: [EMPRESA] };
    montagem.falar('Vendo pneu');
    await flushPromises();

    expect(PrimeirosPassosAPI.pedir).toHaveBeenCalledWith(
      'empresa',
      { conta: 'Vendo pneu' },
      expect.anything()
    );
    expect(montagem.cena.value).toBe('empresa');
  });

  it('o CNPJ que não abriu volta à pergunta, sem montar nem prender', async () => {
    respostas.empresa = { situacao: 'nada', achadas: [] };
    await abrir();
    expect(montagem.naoAbriu.value).toBeNull();

    respostas.empresa = { situacao: 'nada', achadas: [], nao_abriu: 'cnpj' };
    montagem.falar('81.403.412/0001-75');
    await flushPromises();
    expect(montagem.cena.value).toBe('nada');
    expect(montagem.naoAbriu.value).toEqual({
      dito: '81.403.412/0001-75',
      qual: 'cnpj',
      deNovo: false,
    });

    montagem.falar('81.403.412/0001-75');
    await flushPromises();
    expect(montagem.cena.value).toBe('nada');
    expect(montagem.naoAbriu.value.deNovo).toBe(true);
    expect(PrimeirosPassosAPI.pedir).not.toHaveBeenCalledWith(
      'montar',
      undefined,
      expect.anything()
    );

    respostas.empresa = { situacao: 'clara', achadas: [EMPRESA] };
    montagem.falar('Vendo pneu usado');
    await flushPromises();
    expect(montagem.cena.value).toBe('empresa');
    montagem.naoEhMinha();
    expect(montagem.naoAbriu.value).toBeNull();
  });

  it.each([
    ['demorou', () => new Promise(() => {})],
    ['caiu', () => Promise.reject(new Error('rede'))],
  ])('o CNPJ que %s segue o caminho do que não abriu', async (_, espera) => {
    respostas.empresa = { situacao: 'nada', achadas: [] };
    await abrir();
    vi.useFakeTimers();
    let sinal;
    PrimeirosPassosAPI.pedir.mockImplementation((etapa, dados, signal) => {
      sinal = signal;
      return Promise.race([
        espera(),
        new Promise((_ok, falhou) => {
          signal.addEventListener('abort', () => falhou(new Error('parou')));
        }),
      ]);
    });
    montagem.falar('12.ABC.345/01DE-35');
    await vi.advanceTimersByTimeAsync(8000);
    vi.useRealTimers();

    expect(montagem.cena.value).toBe('nada');
    expect(montagem.naoAbriu.value.dito).toBe('12.ABC.345/01DE-35');
    expect(sinal.aborted).toBe(_ === 'demorou');
    // O que o servidor ainda achar daquele número não vale mais.
    expect(PrimeirosPassosAPI.recusar).toHaveBeenCalledOnce();
    expect(aoDesistir).not.toHaveBeenCalled();
  });

  it('o aviso que não chega para de tentar, e a resposta seguinte segue', async () => {
    respostas.empresa = { situacao: 'nada', achadas: [] };
    await abrir();
    vi.useFakeTimers();
    PrimeirosPassosAPI.pedir.mockRejectedValue(new Error('rede'));
    PrimeirosPassosAPI.recusar.mockImplementation(
      signal =>
        new Promise((_, falhou) => {
          signal.addEventListener('abort', () => falhou(new Error('parou')));
        })
    );
    montagem.falar('81.403.412/0001-75');
    await vi.advanceTimersByTimeAsync(0);
    expect(montagem.cena.value).toBe('nada');

    PrimeirosPassosAPI.pedir.mockResolvedValue({
      situacao: 'clara',
      achadas: [EMPRESA],
    });
    montagem.falar('Vendo pneu');
    await vi.advanceTimersByTimeAsync(3000);
    vi.useRealTimers();

    expect(montagem.cena.value).toBe('empresa');
  });

  it('frase comum não tem o prazo do CNPJ', async () => {
    respostas.empresa = { situacao: 'nada', achadas: [] };
    await abrir();
    vi.useFakeTimers();
    PrimeirosPassosAPI.pedir.mockReturnValue(new Promise(() => {}));
    montagem.falar('Vendo pneu aro13');
    await vi.advanceTimersByTimeAsync(9000);
    vi.useRealTimers();

    expect(montagem.cena.value).toBe('lendo');
  });

  it('se ela já contou e o servidor caiu, leva para a lista', async () => {
    respostas.empresa = new Error('rede');
    await abrir();
    expect(montagem.cena.value).toBe('nada');

    montagem.falar('Vendo pneu');
    await flushPromises();
    expect(aoDesistir).toHaveBeenCalledOnce();
  });

  it('"não é a minha empresa" avisa o servidor antes do que ela contar', async () => {
    await abrir();
    let avisado;
    PrimeirosPassosAPI.recusar.mockReturnValue(
      new Promise(resolve => {
        avisado = resolve;
      })
    );
    montagem.naoEhMinha();
    PrimeirosPassosAPI.pedir.mockClear();
    montagem.falar('Vendo bolo');
    await flushPromises();
    expect(PrimeirosPassosAPI.pedir).not.toHaveBeenCalled();

    avisado();
    await flushPromises();
    expect(PrimeirosPassosAPI.pedir).toHaveBeenCalledWith(
      'empresa',
      { conta: 'Vendo bolo' },
      expect.anything()
    );
  });

  it('não repete a correção que falhou', async () => {
    await abrir();
    respostas.corrigir = new Error('rede');
    PrimeirosPassosAPI.pedir.mockClear();
    await montagem.falar('Tira a última etapa');

    expect(PrimeirosPassosAPI.pedir).toHaveBeenCalledOnce();
    expect(montagem.conversa.value.guia).toBeNull();
  });

  it('montagem que volta vazia leva para a lista', async () => {
    respostas.montar = { empresa: null, montado: null };
    await abrir();
    await montagem.seguir();

    expect(aoDesistir).toHaveBeenCalledOnce();
  });

  it('corrige na hora, sem sair da cena', async () => {
    await abrir();
    await montagem.seguir();
    const funil = { etapas: ['Pediu preço', 'Serviço feito'] };
    respostas.corrigir = {
      montado: { ...MONTADO, funil },
      fala: 'Feito.',
      mudou: true,
    };
    await montagem.falar('No lugar de Pago, põe Serviço feito');

    expect(montagem.cena.value).toBe('funil');
    expect(montagem.montado.value.funil).toEqual(funil);
    expect(montagem.conversa.value.guia).toBe('Feito.');
  });

  it('depois da correção, não mostra o ensaio de antes dela', async () => {
    await abrir();
    await cenasAte(3);
    expect(montagem.cena.value).toBe('loja');

    respostas.corrigir = { montado: MONTADO, fala: 'Feito.', mudou: true };
    respostas.ensaiar = new Error('ia');
    await montagem.falar('A gente fecha às 17h');
    await montagem.seguir();

    expect(montagem.falas.value).toEqual([]);
    expect(montagem.cena.value).toBe('montado');
  });

  it('na cena do agente, a conversa fica até chegar a nova', async () => {
    await abrir();
    await cenasAte(4);
    const novas = [{ pergunta: 'Tem pneu?', resposta: 'Sim, até as 17h.' }];
    let chegou;
    respostas.corrigir = { montado: MONTADO, fala: 'Feito.', mudou: true };
    respostas.ensaiar = new Promise(resolve => {
      chegou = resolve;
    });
    await montagem.falar('A gente fecha às 17h');
    expect(montagem.falas.value).toEqual(FALAS);

    chegou({ falas: novas });
    await flushPromises();
    expect(montagem.falas.value).toEqual(novas);
  });

  it('o ensaio que falha é tentado mais uma vez, sem ela perceber', async () => {
    await abrir();
    await cenasAte(4);
    const novas = [{ pergunta: 'Tem pneu?', resposta: 'Sim, até as 17h.' }];
    const ensaios = [{ falas: [] }, { falas: novas }];
    PrimeirosPassosAPI.pedir.mockImplementation(async etapa =>
      etapa === 'ensaiar'
        ? ensaios.shift()
        : { montado: MONTADO, fala: 'Feito.', mudou: true }
    );
    await montagem.falar('A gente fecha às 17h');
    await flushPromises();

    expect(montagem.cena.value).toBe('agente');
    expect(montagem.falas.value).toEqual(novas);
  });

  it.each([
    ['na primeira vez', () => {}],
    ['revendo', () => montagem.rever('agente')],
  ])(
    'se o ensaio falhar de novo na cena do agente, segue para a próxima: %s',
    async (_, preparar) => {
      await abrir();
      await cenasAte(4);
      preparar();
      respostas.corrigir = { montado: MONTADO, fala: 'Feito.', mudou: true };
      respostas.ensaiar = new Error('ia');
      PrimeirosPassosAPI.pedir.mockClear();
      await montagem.falar('A gente fecha às 17h');
      await flushPromises();

      expect(PrimeirosPassosAPI.pedir.mock.calls.map(([nome]) => nome)).toEqual(
        ['corrigir', 'ensaiar', 'ensaiar']
      );
      expect(montagem.cena.value).toBe('montado');
      expect(montagem.revendo.value).toBe(false);
      expect(montagem.conversa.value.guia).toBe('Feito.');
    }
  );

  it('rever o agente sem ensaio faz um na hora, e não repete o que já anda', async () => {
    respostas.ensaiar = { falas: [] };
    await abrir();
    await cenasAte(4);
    expect(montagem.cena.value).toBe('montado');

    let chegou;
    respostas.ensaiar = new Promise(resolve => {
      chegou = resolve;
    });
    PrimeirosPassosAPI.pedir.mockClear();
    montagem.rever('agente');
    montagem.rever('agente');
    expect(PrimeirosPassosAPI.pedir).toHaveBeenCalledOnce();
    expect(montagem.ensaiando.value).toBe(true);

    chegou({ falas: FALAS });
    await flushPromises();
    expect(montagem.ensaiando.value).toBe(false);
    expect(montagem.cena.value).toBe('agente');
    expect(montagem.falas.value).toEqual(FALAS);
  });

  it('quem abre o agente sem ensaio nenhum fica na cena dele', async () => {
    respostas.ensaiar = { falas: [] };
    await abrir();
    await cenasAte(4);
    montagem.rever('agente');
    await flushPromises();

    expect(montagem.cena.value).toBe('agente');
    expect(montagem.revendo.value).toBe(true);
  });

  it('quando ela diz que a empresa é outra, volta a perguntar', async () => {
    await abrir();
    respostas.corrigir = { montado: MONTADO, outra_empresa: true };
    await montagem.falar('Essa não é a minha empresa');

    expect(montagem.cena.value).toBe('nada');
  });

  it('quem volta encontra o que já foi montado', async () => {
    PrimeirosPassosAPI.get.mockResolvedValue({
      data: { empresa: EMPRESA, montado: MONTADO },
    });
    await abrir();

    expect(montagem.cena.value).toBe('montado');
    expect(montagem.voltou.value).toBe(true);
    expect(PrimeirosPassosAPI.pedir.mock.calls.map(([nome]) => nome)).toEqual([
      'ensaiar',
    ]);
  });

  it('se a montagem cair duas vezes, leva para a lista', async () => {
    respostas.montar = new Error('rede');
    await abrir();
    await montagem.seguir();

    expect(aoDesistir).toHaveBeenCalledOnce();
  });

  it('rever uma cena volta para o resumo', async () => {
    await abrir();
    await cenasAte(5);
    montagem.rever('funil');
    expect(montagem.andaSozinha.value).toBe(false);
    await montagem.seguir();

    expect(montagem.cena.value).toBe('montado');
  });

  describe('na hora de conectar o WhatsApp', () => {
    const aoLevar = vi.fn();
    const abrirMontada = async ondeConectou => {
      PrimeirosPassosAPI.get.mockResolvedValue({
        data: { empresa: EMPRESA, montado: MONTADO },
      });
      await abrir({ ondeConectou, aoLevar });
    };

    it('quem parou no meio da conexão volta para ela', async () => {
      await abrirMontada(async () => true);
      expect(montagem.cena.value).toBe('conectar');
      expect(montagem.voltou.value).toBe(true);
    });

    it('sabe em que caixa ficou o teste', async () => {
      PrimeirosPassosAPI.get.mockResolvedValue({
        data: { empresa: EMPRESA, montado: MONTADO, caixa_do_teste: 8 },
      });
      await abrir({ ondeConectou: async () => true });
      expect(montagem.caixaDoTeste.value).toBe(8);
    });

    it('a lista de canais que não veio não prende ninguém', async () => {
      await abrirMontada(async () => {
        throw new Error('rede');
      });
      expect(montagem.cena.value).toBe('montado');
    });

    it('o que ela diz leva a tela, e a resposta fica até a tela andar', async () => {
      await abrirMontada(async () => true);
      respostas.conectar = { ir: 'codigo', numero: '', fala: 'Sem problema.' };
      await montagem.falar('Não consegui ler', { tela: 'qr', oficial: true });
      expect(PrimeirosPassosAPI.pedir).toHaveBeenCalledWith(
        'conectar',
        { pedido: 'Não consegui ler', tela: 'qr', oficial: true },
        expect.anything()
      );
      expect(aoLevar).toHaveBeenCalledWith(respostas.conectar);
      expect(montagem.conversa.value.guia).toBe('Sem problema.');
      montagem.esquecerConversa();
      expect(montagem.conversa.value).toBeNull();
    });
  });
});
