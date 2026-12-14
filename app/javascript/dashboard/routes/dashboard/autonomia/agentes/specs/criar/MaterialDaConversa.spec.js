import { mount } from '@vue/test-utils';
import MaterialDaConversa from '../../components/criar/MaterialDaConversa.vue';

const material = extra => ({
  id: 1,
  nome: 'Tabela de preços.pdf',
  tipo: 'arquivo',
  ...extra,
});
const montar = (estado, extra) =>
  mount(MaterialDaConversa, { props: { material: material(extra), estado } });

describe('MaterialDaConversa', () => {
  it('hides a short extension and says the state in words', () => {
    const wrapper = montar('lendo');
    expect(wrapper.text()).toContain('Tabela de preços');
    expect(wrapper.text()).not.toContain('.pdf');
    expect(wrapper.text()).toContain('AGENTS.JORNADA.CRIAR.MATERIAL.LENDO');
  });

  it.each([
    ['pronto', 'AGENTS.JORNADA.CRIAR.MATERIAL.PRONTO'],
    ['fila', 'AGENTS.JORNADA.CRIAR.MATERIAL.FILA'],
    ['grande', 'AGENTS.JORNADA.CRIAR.MATERIAL.GRANDE'],
    ['atencao', 'AGENTS.JORNADA.CRIAR.MATERIAL.ATENCAO_TEXTO'],
  ])('shows the %s state', (estado, texto) => {
    expect(montar(estado).text()).toContain(texto);
  });

  it('offers "send another" and "remove" only when it could not be read', async () => {
    expect(montar('pronto').find('[data-tirar]').exists()).toBe(false);
    const wrapper = montar('atencao');
    await wrapper.get('[data-mandar-outro]').trigger('click');
    await wrapper.get('[data-tirar]').trigger('click');
    expect(wrapper.emitted('mandarOutro')).toHaveLength(1);
    expect(wrapper.emitted('tirar')).toHaveLength(1);
    expect(
      wrapper.findAll('button').every(b => b.classes().includes('min-h-11'))
    ).toBe(true);
  });

  it('a file over the base limit says why and can only be removed', () => {
    const wrapper = montar('limite');
    expect(wrapper.text()).toContain('AGENTS.JORNADA.CRIAR.MATERIAL.LIMITE');
    expect(wrapper.find('[data-mandar-outro]').exists()).toBe(false);
    expect(wrapper.find('[data-tirar]').exists()).toBe(true);
  });

  it('a file too big can only be removed', () => {
    const wrapper = montar('grande');
    expect(wrapper.find('[data-mandar-outro]').exists()).toBe(false);
    expect(wrapper.find('[data-tirar]').exists()).toBe(true);
  });

  it('keeps a site address whole', () => {
    expect(montar('lendo', { nome: 'www.loja.com.br' }).text()).toContain(
      'www.loja.com.br'
    );
  });

  // #1503 — site mandado pela caixa da base aparece na conversa com globo e endereço inteiro.
  it('shows a website from the base box with a globe, the whole address and no "send another"', () => {
    const site = montar('atencao', {
      nome: 'loja.com.br/precos',
      tipo: 'site',
    });
    expect(site.find('.i-lucide-triangle-alert').exists()).toBe(true);
    expect(site.text()).toContain('loja.com.br/precos');
    expect(site.find('[data-mandar-outro]').exists()).toBe(false);
    expect(site.find('[data-tirar]').exists()).toBe(true);

    const lendo = montar('lendo', { nome: 'loja.com.br', tipo: 'site' });
    expect(lendo.find('.i-lucide-globe').exists()).toBe(true);
    expect(lendo.text()).toContain('loja.com.br');
  });

  // #3532 — com o material do servidor, o balão diz o mesmo que a caixa: site é site, e o passo vem junto.
  describe('com o motivo do servidor', () => {
    const M = 'AGENTS.JORNADA.PAGINA.SABE.MOTIVO';
    const comFonte = (estado, fonte, extra) =>
      mount(MaterialDaConversa, {
        props: {
          material: material({
            nome: 'rodrigovictor.ai',
            tipo: 'site',
            ...extra,
          }),
          estado,
          fonte,
          nomeAgente: 'Duda',
        },
      });

    it('a site that blocks reading says so, never calls it a file, and leads to the conversation', async () => {
      const wrapper = comFonte('atencao', {
        source_type: 'link',
        status: 'failed',
        motivo: 'site_fechado',
      });
      expect(wrapper.text()).toContain(`${M}.SITE_FECHADO.TITULO`);
      expect(wrapper.text()).toContain(`${M}.SITE_FECHADO.TEXTO`);
      expect(wrapper.text()).not.toContain(
        'AGENTS.JORNADA.CRIAR.MATERIAL.ATENCAO'
      );
      await wrapper.get('[data-acao="contar"]').trigger('click');
      await wrapper.get('[data-acao="arquivo"]').trigger('click');
      expect(wrapper.emitted('contar')).toHaveLength(1);
      expect(wrapper.emitted('mandarOutro')).toHaveLength(1);
      expect(wrapper.find('[data-tirar]').exists()).toBe(true);
    });

    it('a site without a reason is still called a site', () => {
      const wrapper = comFonte('atencao', null);
      expect(wrapper.text()).toContain(
        'AGENTS.JORNADA.CRIAR.MATERIAL.ATENCAO_SITE'
      );
    });

    it('says it is trying again while the server reads by itself', () => {
      const wrapper = comFonte('lendo', {
        status: 'processing',
        metadata: { progresso: { tentativa: 2 } },
      });
      expect(wrapper.text()).toContain(`${M}.TENTANDO`);
    });

    it('a weak material that went in is Ready, with what it lacks', () => {
      const wrapper = comFonte('pronto', {
        status: 'ready',
        motivo: 'aceito_com_aviso',
        review: { status: 'accepted', faltou: ['precos', 'prazos'] },
      });
      expect(wrapper.text()).toContain('AGENTS.JORNADA.CRIAR.MATERIAL.PRONTO');
      expect(wrapper.get('[data-aviso]').text()).toContain(`${M}.AVISO`);
    });
  });
});
