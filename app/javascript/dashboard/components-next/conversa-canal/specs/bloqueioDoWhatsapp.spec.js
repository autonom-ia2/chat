// #3419 — a tela do número bloqueado pelo WhatsApp: até quando, o que acontece depois e, para quem pode, outro número.
import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import BloqueioDoWhatsapp from '../faixa-whatsapp/BloqueioDoWhatsapp.vue';

const B = 'CONVERSA_CANAL.WHATSAPP_BLOQUEADO';
const agora = () => Math.floor(Date.now() / 1000);

const montar = props =>
  mount(BloqueioDoWhatsapp, {
    props: { numero: '+55 11 90000-0003', ...props },
    global: {
      plugins: [
        createStore({
          getters: {
            getCurrentAccountId: () => 1,
            'accounts/getAccount': () => () => ({ timezone: 'UTC' }),
          },
        }),
      ],
      stubs: {
        NextButton: {
          props: ['label', 'color'],
          emits: ['click'],
          template:
            '<button :data-cor="color" @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

const depois = wrapper => wrapper.get('[data-bloqueio="depois"]').text();
const botao = (wrapper, chave) =>
  wrapper.findAll('button').find(b => b.text() === `${B}.${chave}`);

describe('BloqueioDoWhatsapp', () => {
  it('com prazo: diz até quando e que a caixa volta sozinha', () => {
    const wrapper = montar({ ate: agora() + 4 * 60 * 60, podeTrocar: true });

    expect(wrapper.text()).toContain(`${B}.TITULO_ATE`);
    expect(depois(wrapper)).toContain(`${B}.SOZINHA_COM_PRAZO`);
    // Com prazo, outro número é opção, não o caminho principal.
    expect(botao(wrapper, 'OUTRO_NUMERO').attributes('data-cor')).toBe('slate');
  });

  it('sem prazo: outro número vem em destaque', () => {
    const wrapper = montar({ ate: null, podeTrocar: true });

    expect(wrapper.text()).toContain(`${B}.TITULO`);
    expect(depois(wrapper)).toContain(`${B}.SOZINHA_SEM_PRAZO`);
    expect(botao(wrapper, 'OUTRO_NUMERO').attributes('data-cor')).toBe('blue');
  });

  it('o prazo passou: não repete o horário e diz que está conferindo', () => {
    const wrapper = montar({ ate: agora() - 60 * 60, podeTrocar: true });

    expect(wrapper.text()).not.toContain(`${B}.TITULO_ATE`);
    expect(depois(wrapper)).toContain(`${B}.VENCEU`);
  });

  it('o login deste número já foi descartado: avisa que ele não volta sozinho', () => {
    const wrapper = montar({ ate: agora() + 60 * 60, liberado: true });

    expect(depois(wrapper)).toContain(`${B}.CONFIRMAR_ANTIGO`);
    expect(depois(wrapper)).not.toContain(`${B}.SOZINHA_COM_PRAZO`);
  });

  it('o login deste número já foi descartado: oferece conectá-lo de novo', async () => {
    const wrapper = montar({ liberado: true, podeTrocar: true });

    await botao(wrapper, 'CONECTAR_ANTIGO').trigger('click');
    expect(wrapper.emitted('antigo')).toHaveLength(1);
    expect(
      botao(montar({ podeTrocar: true }), 'CONECTAR_ANTIGO')
    ).toBeUndefined();
  });

  it('outro número: confirma antes, e só então pede', async () => {
    const wrapper = montar({ podeTrocar: true });

    await botao(wrapper, 'OUTRO_NUMERO').trigger('click');
    expect(wrapper.find('[data-bloqueio="confirmar-outro"]').exists()).toBe(
      true
    );
    expect(wrapper.emitted('trocar')).toBeUndefined();

    await botao(wrapper, 'CONFIRMAR').trigger('click');
    expect(wrapper.emitted('trocar')).toHaveLength(1);
  });

  it('desistir na confirmação volta à explicação', async () => {
    const wrapper = montar({ podeTrocar: true });

    await botao(wrapper, 'OUTRO_NUMERO').trigger('click');
    await botao(wrapper, 'CANCELAR').trigger('click');
    expect(wrapper.find('[data-bloqueio="confirmar-outro"]').exists()).toBe(
      false
    );
    expect(botao(wrapper, 'OUTRO_NUMERO')).toBeDefined();
  });

  it('o membro não troca o número: vê a quem pedir', () => {
    const comNome = montar({ podeTrocar: false, aQuem: ['Carla'] });
    expect(botao(comNome, 'OUTRO_NUMERO')).toBeUndefined();
    expect(comNome.text()).toContain(`${B}.PECA_PARA`);
    expect(comNome.text()).toContain(`${B}.ANALISE_MEMBRO`);

    const semNome = montar({ podeTrocar: false });
    expect(semNome.text()).toContain(`${B}.PECA_AO_ADMIN`);
  });
});
