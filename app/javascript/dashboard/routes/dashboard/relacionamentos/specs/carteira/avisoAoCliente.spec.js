import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import AvisoAoCliente from '../../components/carteira/renovacao/AvisoAoCliente.vue';
import { SITUACAO, situacaoDoAviso } from '../../carteira/avisoAoCliente';
import { abrirAvisoDaCarteira } from '../../carteira/avisoDaRenovacao';
import { useAjustesDaRenovacao } from '../../carteira/useAjustesDaRenovacao';
import { daCarteira } from './apoio';

// #4143 — o cartão "Lembrar o cliente no WhatsApp", com o texto de verdade em
// pt_BR: ligar em um toque, o que cada situação diz e o botão que resolve. Tudo
// inventado.
withFullI18n('pt_BR');

const AUTORIZACAO = {
  marca: 'utility',
  preco: 'R$ 0,035',
  lembretes: 100,
  exemplo: 'R$ 3,50',
  texto: 'O texto inteiro da autorização.',
  versao: 'v9',
  pode: true,
  pedida: false,
};
const DOIS = [
  { id: 1, nome: 'WhatsApp da corretora' },
  { id: 2, nome: 'WhatsApp do pós-venda' },
];
const doServidor = (mudancas = {}) => ({
  ligado: false,
  caixaId: 1,
  caixas: DOIS.slice(0, 1),
  mensagens: [30, 15, 7].map(dias => ({ dias, texto: `Texto dos ${dias}` })),
  botoes: [],
  nestaSemana: 0,
  caiu: false,
  emAnalise: false,
  recusado: false,
  autorizacao: null,
  ...mudancas,
});

let aberto;
const abrir = (mudancas, props = {}) => {
  aberto = mount(AvisoAoCliente, {
    props: { aviso: doServidor(mudancas), ...props },
  });
  return aberto;
};
afterEach(() => {
  aberto?.unmount();
  aberto = null;
});
const textoDe = (w, marca) => w.get(daCarteira(marca)).text();
const tem = (w, marca) => w.find(daCarteira(marca)).exists();
const tocarNaChave = (w, ligado) =>
  w.get('input[role="switch"]').setValue(ligado);
const resolver = w => w.get(daCarteira('resolver-aviso')).trigger('click');

describe('a situação', () => {
  it.each([
    [{ caixas: [] }, SITUACAO.SEM_WHATSAPP],
    [{ caiu: true, autorizacao: AUTORIZACAO }, SITUACAO.DESLIGADO],
    [{ ligado: true }, SITUACAO.LIGADO],
    [{ ligado: true, emAnalise: true }, SITUACAO.EM_ANALISE],
    [{ ligado: true, recusado: true }, SITUACAO.RECUSADO],
    [{ ligado: true, autorizacao: AUTORIZACAO }, SITUACAO.AUTORIZAR],
    [
      { ligado: true, autorizacao: { ...AUTORIZACAO, pode: false } },
      SITUACAO.PEDIR_AUTORIZACAO,
    ],
    [{ ligado: true, caiu: true, autorizacao: AUTORIZACAO }, SITUACAO.CAIU],
  ])('%j é %s', (mudancas, situacao) => {
    expect(situacaoDoAviso(doServidor(mudancas))).toBe(situacao);
  });
});

describe('desligado', () => {
  it('um toque liga; sem custo, nada de preço nem de escolha', async () => {
    const w = abrir();

    expect(tem(w, 'custo-do-aviso')).toBe(false);
    expect(tem(w, 'escolher-caixa-do-aviso')).toBe(false);
    expect(tem(w, 'selo-do-aviso')).toBe(false);

    await tocarNaChave(w, true);

    expect(w.emitted('mudar')).toEqual([[{ ligado: true, autorizar: false }]]);
  });

  it('com custo, o preço vem antes, e o toque autoriza', async () => {
    const w = abrir({ autorizacao: AUTORIZACAO });

    expect(textoDe(w, 'custo-do-aviso')).toBe(
      'Cada mensagem entregue custa R$ 0,035, cobrados pela Meta, dona do WhatsApp. 100 lembretes custam R$ 3,50. Ao ligar, você autoriza este e os outros avisos aos seus clientes, como os de pagamento e de horário marcado.'
    );
    await w.get(daCarteira('ler-autorizacao')).trigger('click');
    expect(textoDe(w, 'texto-da-autorizacao')).toBe(AUTORIZACAO.texto);

    await tocarNaChave(w, true);

    expect(w.emitted('mudar')).toEqual([[{ ligado: true, autorizar: true }]]);
  });

  it('quem não pode autorizar liga sem ver preço e sem aceitar custo', async () => {
    const w = abrir({ autorizacao: { ...AUTORIZACAO, pode: false } });

    expect(tem(w, 'custo-do-aviso')).toBe(false);
    expect(tem(w, 'ler-autorizacao')).toBe(false);

    await tocarNaChave(w, true);

    expect(w.emitted('mudar')).toEqual([[{ ligado: true, autorizar: false }]]);
  });

  it('se a Meta cobra como divulgação, diz que é isso que a pessoa autoriza', () => {
    const w = abrir({ autorizacao: { ...AUTORIZACAO, marca: 'marketing' } });

    expect(textoDe(w, 'custo-do-aviso')).toContain('como divulgação');
  });

  it('no WhatsApp oficial, mostra os botões que o cliente recebe', async () => {
    const w = abrir({ botoes: ['Quero renovar', 'Não quero'] });
    await w.get(daCarteira('ver-mensagens')).trigger('click');

    const [primeiro] = w.findAll(daCarteira('botoes-do-aviso'));
    expect(primeiro.text()).toContain('Quero renovar');
    expect(w.findAll(daCarteira('botoes-do-aviso'))).toHaveLength(3);
  });

  it('mostra os três lembretes prontos', async () => {
    const w = abrir();
    const botao = w.get(daCarteira('ver-mensagens'));

    await botao.trigger('click');

    expect(botao.text()).toBe('Fechar os lembretes');
    expect(botao.attributes('aria-expanded')).toBe('true');
    expect(
      w.findAll(daCarteira('mensagem-do-aviso')).map(item => item.text())
    ).toEqual([
      expect.stringContaining('30 dias antes'),
      expect.stringContaining('15 dias antes'),
      expect.stringContaining('7 dias antes'),
    ]);
  });
});

describe('ligado', () => {
  it.each([
    [
      0,
      'Nenhum lembrete para esta semana. Quando chegar a hora, ele sai sozinho.',
    ],
    [1, 'Nesta semana, 1 seguro entra no lembrete.'],
    [2, 'Nesta semana, 2 seguros entram no lembrete.'],
  ])('com %i seguros na semana, diz o que vem', (nestaSemana, frase) => {
    const w = abrir({ ligado: true, nestaSemana });

    expect(textoDe(w, 'selo-do-aviso')).toBe('Ligado');
    expect(textoDe(w, 'estado-do-aviso')).toBe(frase);
    expect(tem(w, 'resolver-aviso')).toBe(false);
  });

  it('desliga em um toque', async () => {
    const w = abrir({ ligado: true });

    await tocarNaChave(w, false);

    expect(w.emitted('mudar')).toEqual([[{ ligado: false, autorizar: false }]]);
  });

  it('esperando a Meta, diz que falta só isso', () => {
    const w = abrir({ ligado: true, emAnalise: true });

    expect(textoDe(w, 'selo-do-aviso')).toBe('Aguardando o WhatsApp');
    expect(textoDe(w, 'estado-do-aviso')).toContain('saem sozinhos');
    expect(tem(w, 'resolver-aviso')).toBe(false);
  });

  it('falta autorizar: o botão autoriza', async () => {
    const w = abrir({ ligado: true, autorizacao: AUTORIZACAO });

    expect(textoDe(w, 'selo-do-aviso')).toBe('Falta autorizar');
    expect(textoDe(w, 'resolver-aviso')).toBe('Autorizar e começar');
    await resolver(w);

    expect(w.emitted('mudar')).toEqual([[{ ligado: true, autorizar: true }]]);
  });

  it('quem não pode autorizar lê que já foi pedido, ou pede, sem aceitar custo', async () => {
    const naoPode = { ...AUTORIZACAO, pode: false };
    const w = abrir({ ligado: true, autorizacao: naoPode });
    await resolver(w);

    expect(textoDe(w, 'resolver-aviso')).toBe('Pedir autorização');
    expect(w.emitted('mudar')).toEqual([[{ ligado: true }]]);

    await w.setProps({
      aviso: doServidor({
        ligado: true,
        autorizacao: { ...naoPode, pedida: true },
      }),
    });

    expect(textoDe(w, 'estado-do-aviso')).toContain('Pedi a autorização');
    expect(tem(w, 'resolver-aviso')).toBe(false);
  });

  it('o WhatsApp caiu: "Conectar de novo" leva à caixa dele', async () => {
    const w = abrir({ ligado: true, caiu: true });

    expect(textoDe(w, 'selo-do-aviso')).toBe('Parado');
    await resolver(w);

    expect(w.emitted('reconectar')).toEqual([[1]]);
  });

  it('a Meta não aceitou: conectar outro, ou trocar se já houver', async () => {
    const w = abrir({ ligado: true, recusado: true });
    await resolver(w);

    expect(w.emitted('conectar')).toHaveLength(1);

    await w.setProps({
      aviso: doServidor({ ligado: true, recusado: true, caixas: DOIS }),
    });

    expect(tem(w, 'resolver-aviso')).toBe(false);
    expect(tem(w, 'escolher-caixa-do-aviso')).toBe(true);
  });

  it('trocar de WhatsApp nunca aceita custo', async () => {
    const w = abrir({ ligado: true, caixas: DOIS, autorizacao: AUTORIZACAO });

    w.findComponent(ChoiceSelect).vm.$emit('update:modelValue', 2);

    expect(w.emitted('mudar')).toEqual([[{ ligado: true, caixaId: 2 }]]);
  });

  it('com o toque a caminho, só o selo: sem frase, sem botão e sem anúncio', async () => {
    const w = abrir({ autorizacao: AUTORIZACAO });

    await w.setProps({
      aviso: doServidor({ ligado: true, autorizacao: AUTORIZACAO }),
      mudando: 'ligar',
    });

    expect(textoDe(w, 'selo-do-aviso')).toBe('Ligando…');
    expect(tem(w, 'estado-do-aviso')).toBe(false);
    expect(tem(w, 'resolver-aviso')).toBe(false);
    expect(tem(w, 'ler-autorizacao')).toBe(false);
    expect(w.get('[data-relacionamentos="aviso-vivo"]').text()).toBe('');

    await w.setProps({ mudando: 'desligar' });
    expect(textoDe(w, 'selo-do-aviso')).toBe('Desligando…');
    await w.setProps({ mudando: 'mudar' });
    expect(textoDe(w, 'selo-do-aviso')).toBe('Trocando…');
    await w.setProps({ mudando: 'pedir' });
    expect(textoDe(w, 'selo-do-aviso')).toBe('Pedindo…');
  });

  it('o leitor de tela ouve o que mudou depois do toque', async () => {
    const w = abrir();
    const vivo = w.get('[data-relacionamentos="aviso-vivo"]');
    expect(vivo.text()).toBe('');

    await w.setProps({ aviso: doServidor({ ligado: true, emAnalise: true }) });

    expect(vivo.text()).toContain('Aguardando o WhatsApp. Falta só');
  });
});

it('sem WhatsApp na conta: conectar, sem chave', async () => {
  const w = abrir({ caixas: [], caixaId: null });

  expect(w.find('input[role="switch"]').exists()).toBe(false);
  await w.get(daCarteira('conectar-whatsapp')).trigger('click');

  expect(w.emitted('conectar')).toHaveLength(1);
});

describe('guardar o toque', () => {
  const abrirCom = async (fonte, aviso) => {
    const tela = useAjustesDaRenovacao({
      ajustes: vi.fn(async () => ({
        ajustes: { funilId: 1, etapaId: 11, dias: 60 },
        aviso: doServidor(aviso),
      })),
      ...fonte,
    });
    await tela.carregar();
    return tela;
  };

  it('muda já no toque, fica com a resposta e não mexe no rascunho', async () => {
    let responder;
    const mudarAviso = vi.fn(
      () =>
        new Promise(resolve => {
          responder = resolve;
        })
    );
    const tela = await abrirCom({ mudarAviso });
    tela.rascunho.value = { ...tela.rascunho.value, dias: 45 };

    const indo = tela.mudarAviso({ ligado: true });
    // O segundo toque, com o primeiro a caminho, não manda outro pedido.
    await tela.mudarAviso({ ligado: false });

    expect(tela.conta.value.aviso.ligado).toBe(true);
    expect(tela.mudandoAviso.value).toBe('ligar');
    responder(doServidor({ ligado: true, emAnalise: true }));
    await indo;

    expect(mudarAviso).toHaveBeenCalledTimes(1);
    expect(tela.conta.value.aviso.emAnalise).toBe(true);
    expect(tela.rascunho.value.dias).toBe(45);
  });

  it('trocar o WhatsApp não manda ligar, e só o toque que autoriza leva a autorização', async () => {
    const mudarAviso = vi.fn(async () => doServidor({ ligado: true }));
    const tela = await abrirCom({ mudarAviso }, { autorizacao: AUTORIZACAO });

    await tela.mudarAviso({ ligado: false, caixaId: 2 });
    tela.conta.value = {
      ...tela.conta.value,
      aviso: doServidor({ autorizacao: AUTORIZACAO }),
    };
    await tela.mudarAviso({ ligado: true, autorizar: true });

    expect(mudarAviso.mock.calls.map(([pedido]) => pedido)).toEqual([
      { caixaId: 2, autorizacao: null },
      { ligado: true, caixaId: 1, autorizacao: AUTORIZACAO },
    ]);
  });

  it.each([
    [{ ligado: true }, {}, 'ligar'],
    [{ ligado: false }, { ligado: true }, 'desligar'],
    [{ ligado: true, autorizar: true }, { ligado: true }, 'autorizar'],
    [{ ligado: true, caixaId: 2 }, { ligado: true }, 'mudar'],
    [{ ligado: true }, { ligado: true }, 'pedir'],
  ])('não guardou %j: volta atrás e diz o quê', async (toque, antes, erro) => {
    const mudarAviso = vi.fn().mockRejectedValue(new Error('500'));
    const tela = await abrirCom({ mudarAviso }, antes);

    await tela.mudarAviso(toque);

    expect(tela.erroDoAviso.value).toBe(erro);
    expect(tela.conta.value.aviso).toEqual(doServidor(antes));
  });
});

describe('o aviso no sino', () => {
  const abrirDoSino = async meta => {
    const router = { push: vi.fn() };
    await abrirAvisoDaCarteira(
      { id: 1, primaryActorId: 2, primaryActorType: 'x', meta },
      {
        store: { dispatch: vi.fn() },
        router,
        meta: { value: { unreadCount: 1 } },
      }
    );
    return router.push.mock.calls[0][0].name;
  };

  it('o pedido de autorização abre os ajustes; o do dia, os seguros em renovação', async () => {
    expect(await abrirDoSino({ pedido: 'autorizar_lembrete' })).toBe(
      'relacionamentos_renovacoes'
    );
    expect(await abrirDoSino({ quantos: 2 })).toBe('relationships_home');
    expect(await abrirDoSino(null)).toBe('relationships_home');
  });
});
