import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LinhaLigacoes from '../../components/pagina/LinhaLigacoes.vue';

// #3759 — com a porta oficial na conta, a linha "Ligações" não manda mais a caixa da API oficial ao QR Code: com as
// ligações ligadas ela promete o atendimento, sem elas leva à aba de ligações da caixa, e em coexistência diz por quê.
// Sem a porta, tudo como antes.
withFullI18n('pt_BR');

const abrirCaixa = vi.fn();
const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ installationName: ref('Hub2You') }),
}));
vi.mock('../../composables/usePermissoesDaJornada', () => ({
  usePermissoesDaJornada: () => ({
    podeColocarChave: ref(true),
    podeConectarCanal: ref(true),
  }),
}));
vi.mock('../../composables/useLigacoesDoAgente', async importOriginal => ({
  ...(await importOriginal()),
  useCaminhosDasLigacoes: () => ({ colocarChave: vi.fn(), abrirCaixa }),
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

  it('com "Receber ligações" desmarcado, diz que está pausado e o que marcar', () => {
    const linha = montar({
      canal: {
        recebe_ligacao: false,
        whatsapp: true,
        oficial: true,
        pausado: true,
      },
    });

    expect(linha.text()).toContain('estão pausadas');
    expect(linha.text()).toContain('Receber ligações');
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

    await linha.find('[data-pedir-ajuda]').trigger('click');
    expect(push).toHaveBeenCalledWith({ name: 'central_de_ajuda' });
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
