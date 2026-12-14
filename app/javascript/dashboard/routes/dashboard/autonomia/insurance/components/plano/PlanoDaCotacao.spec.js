import { describe, it, expect, vi, beforeEach } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import PlanoDaCotacao from './PlanoDaCotacao.vue';
import { faleComAGente } from './faleComAGente';
import { usePlanoDaCotacao } from './usePlanoDaCotacao';
import { statusDaConexao } from '../conexao/statusDaConexao';

// #3719 PR 3c — o plano do Agente de Cotação na página: o que vai no topo (suspensa, pausa) e o que vai na faixa
// (dias guardados, dias grátis contando, cobrança).
const api = vi.hoisted(() => ({ plano: vi.fn() }));
vi.mock('dashboard/api/autonomiaInsurance', () => ({ default: api }));
const agenteDaConta = vi.hoisted(() => ({ ref: null, estado: null }));
vi.mock('../agente/useAgenteDaCotacao', async () => {
  const { computed } = await import('vue');
  return {
    useAgenteDaCotacao: () => ({
      agente: agenteDaConta.ref,
      nome: computed(() => 'Duda'),
      estado: agenteDaConta.estado,
    }),
  };
});

const permissao = vi.hoisted(() => ({ pode: true }));
vi.mock('dashboard/composables/useCanManage', async () => {
  const { computed } = await import('vue');
  return { useCanManage: () => computed(() => permissao.pode) };
});

const montar = (lugar, aba = 'agente') =>
  mount(PlanoDaCotacao, {
    props: { lugar, aba },
    global: {
      stubs: {
        FaixaDaSuspensao: {
          props: ['comAgente'],
          template: '<div data-suspensa :data-com-agente="comAgente" />',
        },
        PlanoNaPagina: {
          props: ['plano', 'nome', 'fonte', 'voltouNoTopo'],
          template:
            '<div data-plano-na-pagina :data-situacao="plano.situacao" :data-nome="nome" :data-voltou="voltouNoTopo" />',
        },
      },
    },
  });

describe('PlanoDaCotacao', () => {
  const estado = usePlanoDaCotacao();
  beforeEach(() => {
    agenteDaConta.ref = ref(null);
    agenteDaConta.estado = ref('cotando');
    api.plano.mockReset();
    permissao.pode = true;
    statusDaConexao.value = null;
    estado.plano.value = null;
    estado.marcarBloqueada(false);
  });

  it('sem plano e sem suspensão, nada aparece', () => {
    expect(montar('faixa').html()).not.toContain('data-');
    expect(montar('topo').html()).not.toContain('data-');
  });

  it('o plano começou e o agente não existe: os dias guardados na faixa', () => {
    estado.plano.value = {
      situacao: 'gratis',
      agente_criado: false,
      dias_gratis: 7,
    };
    const wrapper = montar('faixa');
    expect(wrapper.find('[data-dias-guardados]').exists()).toBe(true);
    expect(wrapper.find('[data-plano-na-pagina]').exists()).toBe(false);
  });

  it('os dias guardados dizem o passo que falta nesta aba, e param de mandar conectar quando conecta', async () => {
    estado.plano.value = {
      situacao: 'gratis',
      agente_criado: false,
      dias_gratis: 7,
    };
    const texto = aba =>
      montar('faixa', aba).get('[data-dias-guardados]').text();
    const P = 'INSURANCE.PLANO.GUARDADOS';

    expect(texto('conexao')).toContain(`${P}_TEXTO`);
    statusDaConexao.value = 'not_configured';
    expect(texto('conexao')).toContain(`${P}_CONECTE`);
    expect(texto('agente')).toContain(`${P}_TEXTO`);
    statusDaConexao.value = 'degraded';
    expect(texto('conexao')).toContain(`${P}_CONECTE`);
    statusDaConexao.value = 'ready';
    expect(texto('conexao')).toContain(`${P}_CONECTADO`);
    permissao.pode = false;
    expect(texto('conexao')).toContain(`${P}_SO_VE`);
  });

  it('o agente nasce com os dias guardados: a faixa relê o plano e mostra os dias contando', async () => {
    estado.plano.value = { situacao: 'gratis', agente_criado: false };
    api.plano.mockResolvedValue({
      data: {
        payload: { situacao: 'gratis', agente_criado: true, dias_restantes: 7 },
      },
    });
    const wrapper = montar('faixa');
    montar('topo');

    agenteDaConta.ref.value = { id: 9 };
    await flushPromises();

    expect(api.plano).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-dias-guardados]').exists()).toBe(false);
    expect(wrapper.find('[data-plano-na-pagina]').exists()).toBe(true);
  });

  it('nos dias grátis, a faixa do plano com o nome do agente; o topo fica vazio', () => {
    estado.plano.value = {
      situacao: 'gratis',
      agente_criado: true,
      dias_gratis: 7,
    };
    expect(
      montar('faixa').get('[data-plano-na-pagina]').attributes('data-nome')
    ).toBe('Duda');
    expect(montar('topo').find('[data-plano-na-pagina]').exists()).toBe(false);
  });

  it('#3807: o OK no cartão do topo: a faixa de baixo nasce dizendo que o agente voltou; parar depois tira o aviso', async () => {
    estado.plano.value = {
      situacao: 'pausado',
      agente_criado: true,
      senha_recusada: true,
    };
    estado.atualizar({ situacao: 'pagando', aceite: { espera_conexao: true } });
    // A resposta sem `senha_recusada`: a senha voltou, e o que se sabia antes não fica.
    expect(estado.plano.value.senha_recusada).toBe(false);
    expect(estado.plano.value.agente_criado).toBe(true);
    const faixa = montar('faixa');
    expect(faixa.get('[data-plano-na-pagina]').attributes('data-voltou')).toBe(
      'true'
    );

    estado.atualizar({ situacao: 'pagando', aceite: null, parada: {} });
    await faixa.vm.$nextTick();
    expect(faixa.get('[data-plano-na-pagina]').attributes('data-voltou')).toBe(
      'false'
    );
  });

  it('em pausa, o aviso vai para o topo e sai da faixa', () => {
    estado.plano.value = { situacao: 'pausado', agente_criado: true };
    expect(
      montar('topo').get('[data-plano-na-pagina]').attributes('data-situacao')
    ).toBe('pausado');
    expect(montar('faixa').find('[data-plano-na-pagina]').exists()).toBe(false);
    expect(estado.paradoPeloPlano.value).toBe(true);
  });

  it('suspensa: o aviso da suspensão no topo, mesmo sem plano; na tela antiga, junto', () => {
    estado.marcarBloqueada(true);
    expect(montar('topo').find('[data-suspensa]').exists()).toBe(true);
    expect(montar('faixa').find('[data-suspensa]').exists()).toBe(false);
    expect(montar('tudo').find('[data-suspensa]').exists()).toBe(true);
    expect(estado.paradoPeloPlano.value).toBe(true);
  });

  it('suspensa sem agente: o aviso não fala de cotação em andamento', () => {
    const comAgente = () =>
      montar('topo').get('[data-suspensa]').attributes('data-com-agente');
    estado.marcarBloqueada(true);
    expect(comAgente()).toBe('true');
    agenteDaConta.estado.value = 'sem_agente';
    expect(comAgente()).toBe('false');
  });
});

describe('faleComAGente', () => {
  const texto = { mensagem: 'Olá, conta X', assunto: 'Assunto' };

  it('com o WhatsApp de vendas, abre o WhatsApp só com os dígitos e a mensagem pronta', () => {
    const destino = faleComAGente(
      {
        hub2youWhatsappVendas: '+55 (11) 99999-0000',
        whatsappConnectionHelpEmail: 'a@b.test',
      },
      texto
    );
    expect(destino.tipo).toBe('whatsapp');
    expect(destino.endereco).toBe(
      'https://wa.me/5511999990000?text=Ol%C3%A1%2C%20conta%20X'
    );
  });

  it('sem o número, o e-mail da equipe; sem nenhum dos dois, nada', () => {
    const email = faleComAGente(
      { whatsappConnectionHelpEmail: ' a@b.test ' },
      texto
    );
    expect(email.tipo).toBe('email');
    expect(email.endereco).toBe(
      'mailto:a@b.test?subject=Assunto&body=Ol%C3%A1%2C%20conta%20X'
    );
    expect(faleComAGente({}, texto)).toBeNull();
  });
});
