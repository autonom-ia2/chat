import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LinhaLigacoes from '../../components/pagina/LinhaLigacoes.vue';

// #3759 — com a porta oficial na conta, a linha "Ligações" não manda mais a caixa da API oficial ao QR Code: com as
// ligações ligadas ela promete o atendimento, sem elas leva à aba de ligações da caixa, e em coexistência diz por quê.
// Sem a porta, tudo como antes.
withFullI18n('pt_BR');

const abrirCaixa = vi.fn();
const colocarChave = vi.fn();
// #3845: a equipe (sem a chave) também vê a linha.
const permissoes = vi.hoisted(() => ({ chave: true }));
const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ installationName: ref('Hub2You') }),
}));
vi.mock('../../composables/usePermissoesDaJornada', () => ({
  usePermissoesDaJornada: () => ({
    podeColocarChave: ref(permissoes.chave),
    podeConectarCanal: ref(true),
  }),
}));
vi.mock('../../composables/useLigacoesDoAgente', async importOriginal => ({
  ...(await importOriginal()),
  useCaminhosDasLigacoes: () => ({ colocarChave, abrirCaixa }),
}));

const REGRA = {
  inbound: true,
  answer: { business_hours: 'now', outside: 'now', rings: 4 },
};

const montar = ({ canal, porta = true, regra = REGRA, podeGerenciar = true }) =>
  mount(LinhaLigacoes, {
    props: {
      nome: 'Bia',
      podeGerenciar,
      ligacoes: {
        regra,
        chave_propria: true,
        atende: true,
        pronta: true,
        porta_oficial: porta,
        canal: { id: 43, nome: '5511999990000', com_horario: false, ...canal },
      },
    },
    global: {
      stubs: {
        PedirAjudaAEquipe: true,
        AgenteBotao: {
          emits: ['click'],
          template:
            '<button v-bind="$attrs" @click="$emit(\'click\')"><slot /></button>',
        },
      },
    },
  });

describe('LinhaLigacoes com a porta oficial', () => {
  beforeEach(() => {
    abrirCaixa.mockClear();
    push.mockClear();
  });

  it('promete o atendimento na caixa da API oficial com as ligações ligadas', () => {
    const linha = montar({
      canal: { recebe_ligacao: true, whatsapp: true, oficial: true },
    });

    expect(linha.attributes('data-estado')).toBe('ligado');
    expect(linha.text()).toContain('Bia atende as ligações do 5511999990000.');
    expect(linha.text()).not.toContain('QR Code');
  });

  it('sem as ligações ligadas, leva à aba de ligações da caixa oficial', async () => {
    const linha = montar({
      canal: { recebe_ligacao: false, whatsapp: true, oficial: true },
    });

    expect(linha.attributes('data-estado')).toBe('canal_sem_ligacao');
    expect(linha.text()).toContain(
      'O 5511999990000 ainda não recebe ligações.'
    );
    expect(linha.text()).not.toContain('QR Code');
    expect(linha.find('[data-por-no-whatsapp]').exists()).toBe(false);

    await linha.find('[data-abrir-caixa]').trigger('click');
    expect(abrirCaixa).toHaveBeenCalledWith(
      43,
      'Bia',
      'calls-configuration',
      true
    );
  });

  it('com "Receber ligações" desmarcado, diz que está pausado e o que fazer', () => {
    const linha = montar({
      canal: {
        recebe_ligacao: false,
        whatsapp: true,
        oficial: true,
        pausado: true,
      },
    });

    expect(linha.text()).toContain('estão pausadas');
    expect(linha.text()).toContain('voltarem a tocar');
    expect(linha.find('[data-abrir-caixa]').exists()).toBe(true);
  });

  it('no WhatsApp oficial em que a porta não atende, diz quem libera e leva à ajuda', async () => {
    const linha = montar({
      canal: { recebe_ligacao: false, whatsapp: false, sem_porta: true },
    });

    expect(linha.text()).toContain('ainda não pode receber ligações');
    expect(linha.text()).toContain('equipe da Hub2You');
    expect(linha.text()).not.toContain('Só o WhatsApp recebe ligações');
    expect(linha.find('[data-por-no-whatsapp]').exists()).toBe(false);

    // DA, 12/12: o pedido vai no e-mail pronto, com o canal, e não numa lista de artigos.
    const pedido = linha.findComponent({ name: 'PedirAjudaAEquipe' });
    expect(pedido.props()).toMatchObject({
      motivo: 'SEM_PORTA',
      prefixo: 'CANAL_LIGACOES.AJUDA',
      oficial: true,
      caixa: { id: 43, name: '5511999990000' },
    });
  });

  // DA, 12/12: quem não gerencia o agente também chega na ajuda; senão, a linha diz o problema e não leva a lugar nenhum.
  it('quem não gerencia o agente também tem o Pedir ajuda', () => {
    const linha = montar({
      canal: { recebe_ligacao: false, whatsapp: false, sem_porta: true },
      podeGerenciar: false,
    });

    expect(linha.find('[data-pedir-ajuda]').exists()).toBe(true);
  });

  it('em coexistência, diz por que não recebe e oferece outro WhatsApp', () => {
    const linha = montar({
      canal: { recebe_ligacao: false, whatsapp: false, coexistencia: true },
    });

    expect(linha.text()).toContain('tocam só no celular');
    expect(linha.find('[data-abrir-caixa]').exists()).toBe(false);
    expect(linha.find('[data-por-no-whatsapp]').exists()).toBe(true);
  });

  // DA, 12/12: quem não gerencia o agente não vê botão; a linha diz quem resolve.
  it('em coexistência, para quem não gerencia o agente, diz quem resolve', () => {
    const linha = montar({
      canal: { recebe_ligacao: false, whatsapp: false, coexistencia: true },
      podeGerenciar: false,
    });

    expect(linha.text()).toContain('Peça para quem administra a conta');
  });

  it('em canal que não é WhatsApp, não fala só do QR Code', () => {
    const linha = montar({ canal: { recebe_ligacao: false, whatsapp: false } });

    expect(linha.text()).toContain('Só o WhatsApp recebe ligações.');
    expect(linha.text()).not.toContain('QR Code');
  });

  it('sem a porta na conta, segue como antes', async () => {
    const outro = montar({
      porta: false,
      canal: { recebe_ligacao: false, whatsapp: false },
    });
    expect(outro.text()).toContain('com o QR Code');

    const waha = montar({
      porta: false,
      canal: { recebe_ligacao: false, whatsapp: true },
    });
    expect(waha.text()).toContain('Atender ligações pelo painel');
    await waha.find('[data-abrir-caixa]').trigger('click');
    expect(abrirCaixa).toHaveBeenCalledWith(43, 'Bia', 'ligacoes', true);
  });
});

// #3845 — sem o nome da corretora o contratado não atende: a linha não diz que a plataforma está preparando nem que a
// pessoa não precisa fazer nada; mostra o que falta e leva ao campo, como a gaveta.
describe('LinhaLigacoes sem o nome da corretora (#3845)', () => {
  const abrir = ({ podeGerenciar = true, ...ligacoes } = {}) =>
    mount(LinhaLigacoes, {
      props: {
        nome: 'Bia',
        podeGerenciar,
        ligacoes: {
          regra: REGRA,
          chave_propria: true,
          atende: true,
          pronta: false,
          falta: 'corretora',
          canal: {
            id: 43,
            nome: 'WhatsApp Vendas',
            recebe_ligacao: true,
            whatsapp: true,
            com_horario: false,
          },
          ...ligacoes,
        },
      },
      global: {
        stubs: {
          PedirAjudaAEquipe: true,
          AgenteBotao: {
            props: ['variante'],
            emits: ['click'],
            template:
              '<button v-bind="$attrs" :data-variante="variante" @click="$emit(\'click\')"><slot /></button>',
          },
        },
      },
    });

  beforeEach(() => {
    permissoes.chave = true;
    colocarChave.mockClear();
  });

  it('diz que falta o nome, que até lá toca para a equipe, e o botão leva ao campo', async () => {
    const linha = abrir();
    expect(linha.attributes('data-estado')).toBe('preparando');
    expect(linha.text()).not.toContain('não precisa fazer nada');
    expect(linha.find('[data-aviso-chave]').exists()).toBe(false);
    expect(linha.text()).toContain(
      'Falta o nome da corretora para Bia atender ligações.'
    );
    expect(linha.get('[data-ate-la]').text()).toBe(
      'Até lá, as ligações tocam só para a equipe.'
    );
    expect(linha.get('[data-regra]').text()).toContain('Quando começar: ');
    const botao = linha.get('[data-acao-do-aviso="escrever-corretora"]');
    expect(botao.text()).toBe('Escrever o nome da corretora');
    await botao.trigger('click');
    expect(linha.emitted('corretora')).toHaveLength(1);
    expect(linha.find('[data-alterar="ligacoes"]').exists()).toBe(true);
  });

  it('em preparo de verdade (com o nome), segue dizendo que a plataforma prepara', () => {
    const linha = abrir({ falta: 'preparo' });
    expect(linha.get('[data-preparando-texto]').text()).toContain(
      'Você não precisa fazer nada'
    );
    expect(linha.get('[data-regra]').text()).toContain('Quando começar: ');
    expect(linha.find('[data-aviso-chave]').exists()).toBe(false);
    expect(linha.find('[data-acao-do-aviso]').exists()).toBe(false);
  });

  it('faltando também a chave, a lista dos dois, cada um com o seu botão', async () => {
    const linha = abrir({ chave_propria: false });
    expect(linha.attributes('data-estado')).toBe('sem_chave');
    expect(linha.find('[data-aviso-chave]').exists()).toBe(false);
    expect(linha.get('[data-falta]').text()).toContain(
      'Falta para Bia atender:'
    );
    expect(linha.find('[data-acao-do-aviso]').exists()).toBe(false);
    // Primeiro o que falta, depois a regra "Quando começar"; o nome é o botão principal.
    const html = linha.html();
    expect(html.indexOf('data-falta=')).toBeLessThan(
      html.indexOf('data-regra')
    );
    expect(linha.get('[data-regra]').text().startsWith('Quando começar')).toBe(
      true
    );
    expect(linha.get('[data-falta-escrever]').attributes('data-variante')).toBe(
      'primario'
    );
    await linha.get('[data-falta-escrever]').trigger('click');
    expect(linha.emitted('corretora')).toHaveLength(1);
    await linha.get('[data-falta-colocar]').trigger('click');
    expect(colocarChave).toHaveBeenCalledWith('Bia');
  });

  it('quem não pode colocar a chave lê quem coloca e ainda escreve o nome da corretora', async () => {
    permissoes.chave = false;
    const linha = abrir({ chave_propria: false });
    expect(linha.find('[data-falta-colocar]').exists()).toBe(false);
    expect(linha.get('[data-falta-chave]').text()).toContain(
      'Peça a quem administra a conta para conectar.'
    );
    await linha.get('[data-falta-escrever]').trigger('click');
    expect(linha.emitted('corretora')).toHaveLength(1);
  });

  it('quem não gerencia o agente lê quem resolve, sem botão', () => {
    const linha = abrir({ podeGerenciar: false });
    expect(linha.get('[data-corretora-equipe]').text()).toContain(
      'Quem cuida dos agentes escreve o nome'
    );
    expect(linha.find('button').exists()).toBe(false);
  });

  it('só a chave faltando: o quadro da chave, sem falar da corretora', () => {
    const linha = abrir({ chave_propria: false, falta: 'preparo' });
    expect(linha.get('[data-aviso-chave]').text()).not.toContain('corretora');
    expect(linha.find('[data-acao-do-aviso="colocar-chave"]').exists()).toBe(
      true
    );
  });
});
