import { describe, it, expect, vi, beforeEach } from 'vitest';
import { flushPromises, mount } from '@vue/test-utils';
import FaixaDaSuspensao from './FaixaDaSuspensao.vue';

// #3719 PR 3c — o aviso da suspensão: o que acontece com quem chama, com quem falar e, sem aplicativo de e-mail no
// computador, o endereço para copiar.
const quem = vi.hoisted(() => ({ admin: true, nomes: 'Ana Souza' }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => quem.admin) }) };
});
vi.mock('../agente/useQuemAdministraAConta', async () => {
  const { computed } = await import('vue');
  return {
    useQuemAdministraAConta: () => ({ nomes: computed(() => quem.nomes) }),
  };
});
vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return {
    useAccount: () => ({
      accountId: ref(7),
      currentAccount: ref({ name: 'Conta Exemplo' }),
    }),
  };
});
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return {
    useMapGetter: () =>
      ref({ whatsappConnectionHelpEmail: 'ajuda@exemplo.test' }),
  };
});
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: () => ({ href: '/central' }) }),
}));
const copiar = vi.hoisted(() => vi.fn());
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: copiar }));

const S = 'INSURANCE.PLANO.SUSPENSA';
const montar = props => mount(FaixaDaSuspensao, { props });

describe('FaixaDaSuspensao', () => {
  beforeEach(() => {
    quem.admin = true;
    quem.nomes = 'Ana Souza';
    copiar.mockReset();
  });

  it('com agente, quem chama fica com a equipe; sem agente, fala do que não dá para fazer', () => {
    expect(montar({ comAgente: true }).text()).toContain(`${S}.TEXTO`);
    const sem = montar({ comAgente: false });
    expect(sem.text()).toContain(`${S}.TEXTO_SEM_AGENTE`);
    expect(sem.find('[data-cotacoes-andando]').exists()).toBe(false);
  });

  it('quem não administra lê a quem avisar; quem administra, não', () => {
    expect(montar().find('[data-avise-quem-administra]').exists()).toBe(false);
    quem.admin = false;
    expect(montar().get('[data-avise-quem-administra]').text()).toBe(
      `${S}.QUEM_ADMINISTRA`
    );
    quem.nomes = '';
    expect(montar().get('[data-avise-quem-administra]').text()).toBe(
      `${S}.QUEM_ADMINISTRA_GERAL`
    );
  });

  it('o endereço fica escrito e dá para copiar; se não copiar, a tela diz como', async () => {
    const wrapper = montar();
    expect(wrapper.get('[data-endereco]').text()).toBe('ajuda@exemplo.test');

    copiar.mockResolvedValueOnce();
    await wrapper.get('[data-copiar-endereco]').trigger('click');
    await flushPromises();
    expect(copiar).toHaveBeenCalledWith('ajuda@exemplo.test');
    expect(wrapper.get('[data-copiar-endereco]').text()).toBe(
      'INSURANCE.FALE.COPIADO'
    );

    copiar.mockRejectedValueOnce(new Error('sem permissão'));
    await wrapper.get('[data-copiar-endereco]').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('INSURANCE.FALE.NAO_COPIOU');
  });
});
