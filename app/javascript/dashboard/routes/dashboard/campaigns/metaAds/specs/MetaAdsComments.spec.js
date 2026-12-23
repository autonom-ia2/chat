import { flushPromises, mount } from '@vue/test-utils';
import { useAlert } from 'dashboard/composables';
import { withFullI18n } from '../../../../../../../../vitest.i18n';
import MetaAdsComments from '../components/comentarios/MetaAdsComments.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const i18n = withFullI18n('en');
const KEY = 'CRM_KANBAN.META_ADS_HUB.GESTAO.COMMENTS';
const said = key => i18n.global.t(`${KEY}.${key}`);

const comment = (id, minutes = 30) => ({
  id,
  author: { name: null, username: `p${id}`, is_page: false },
  text: `comentário ${id}`,
  created_time: new Date(Date.now() - minutes * 60000).toISOString(),
  hidden: false,
  can_reply: true,
  can_hide: true,
  can_delete: true,
  can_reply_private: true,
  private_reply_expired: false,
  private_reply: null,
  replies: [],
});

const ready = comments => ({
  status: 'ready',
  account: { username: 'loja' },
  comments,
  total: comments.length,
  next_cursor: null,
});

const adaptador = data => ({
  listar: vi.fn().mockResolvedValue(data),
  mais: vi.fn(),
  responder: vi.fn(),
  ocultar: vi.fn(),
  apagar: vi.fn(),
  privado: vi.fn(),
  entrar: vi.fn(),
});

const refused = (status, code) =>
  Object.assign(new Error(code), {
    response: { status, data: { error: code } },
  });

let wrapper;
const mountShell = async (abas, extra = {}) => {
  wrapper = mount(MetaAdsComments, {
    props: { adId: '120', abas, canManage: true, ...extra },
    global: { stubs: { Spinner: true, Dialog: true } },
  });
  await flushPromises();
  return wrapper;
};

// A casca dos comentários (#2196): o motivo que o servidor dá vira o aviso certo, e "Ver mais" nunca junta a página
// de uma aba na outra.
describe('MetaAdsComments (#2196)', () => {
  beforeEach(() => vi.clearAllMocks());
  afterEach(() => wrapper?.unmount());

  it('says why a private reply was refused and reads the tab again', async () => {
    const ig = adaptador(ready([comment('1')]));
    ig.privado.mockRejectedValue(refused(422, 'private_reply_done'));
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);

    await shell
      .findComponent({ name: 'MetaAdsCommentRow' })
      .props('acoes')
      .privado(comment('1'), 'Oi');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(said('ERRORS.PRIVATE_REPLY_DONE'));
    expect(ig.listar).toHaveBeenCalledTimes(2);
  });

  // #2543: a Meta conta o privado em bytes. 600 letras com acento são 1200 bytes: a caixa avisa e não manda.
  it('counts the private reply in bytes: accented text under 1000 letters is too long', async () => {
    const ig = adaptador(ready([comment('1')]));
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);
    const accented = 'ã'.repeat(600);

    await shell.find('[data-ad-comment-private]').trigger('click');
    const field = shell.find('[data-ad-comment-composer] textarea');
    expect(field.attributes('maxlength')).toBeUndefined();
    await field.setValue(accented);

    expect(shell.find('[data-ad-comment-too-long]').text()).toBe(
      said('ERRORS.TEXT_TOO_LONG')
    );
    expect(field.attributes('aria-invalid')).toBe('true');
    expect(
      shell.find('[data-ad-comment-send]').attributes('disabled')
    ).toBeDefined();
    await shell.find('[data-ad-comment-composer]').trigger('submit');
    expect(ig.privado).not.toHaveBeenCalled();

    await field.setValue('ã'.repeat(500));
    expect(shell.find('[data-ad-comment-too-long]').exists()).toBe(false);
  });

  it('keeps the public reply limit in letters, without the byte warning', async () => {
    const ig = adaptador(ready([comment('1')]));
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);

    await shell.find('[data-ad-comment-reply]').trigger('click');
    const field = shell.find('[data-ad-comment-composer] textarea');
    await field.setValue('ã'.repeat(600));

    expect(field.attributes('maxlength')).toBe('1000');
    expect(shell.find('[data-ad-comment-too-long]').exists()).toBe(false);
  });

  it('says the reason in the words of its own network on the Facebook tab (#2197)', async () => {
    const fb = adaptador(ready([comment('1')]));
    fb.ocultar.mockRejectedValue(refused(422, 'meta_unavailable'));
    const shell = await mountShell([{ key: 'FACEBOOK', adaptador: fb }]);

    await shell
      .findComponent({ name: 'MetaAdsCommentRow' })
      .props('acoes')
      .ocultar(comment('1'), true);
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      said('FACEBOOK.ERRORS.META_UNAVAILABLE')
    );
    expect(said('FACEBOOK.ERRORS.META_UNAVAILABLE')).toContain('Facebook');
  });

  it('shows a photo-only comment with the photo label, not as an empty line (#2197)', async () => {
    const fb = adaptador(
      ready([{ ...comment('1'), text: null, attachment: 'photo' }])
    );
    const shell = await mountShell([{ key: 'FACEBOOK', adaptador: fb }]);

    expect(shell.find('[data-ad-comment-attachment]').text()).toBe(
      said('ATTACHMENT_PHOTO')
    );
  });

  it('falls back to the generic message for an unknown code', async () => {
    const ig = adaptador(ready([comment('1')]));
    ig.ocultar.mockRejectedValue(refused(422, 'something_new'));
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);

    await shell
      .findComponent({ name: 'MetaAdsCommentRow' })
      .props('acoes')
      .ocultar(comment('1'), true);

    expect(useAlert).toHaveBeenCalledWith(said('MANAGE_ERROR'));
  });

  it('asks for an administrator when the login is refused with 403', async () => {
    const ig = adaptador({ ...ready([]), status: 'needs_login' });
    ig.entrar.mockRejectedValue(refused(403, 'forbidden'));
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);

    await shell
      .find('[data-ad-comments-action="needs_login"]')
      .trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(said('LOGIN_ADMIN'));
  });

  // #2359 (decisão A): sem a caixa do Messenger da Página, ninguém lê; o botão de conectar é de quem cria caixas.
  describe('Facebook Page inbox (#2359)', () => {
    const fbWith = status =>
      adaptador({ status, comments: [], total: 0, next_cursor: null });

    it('without the Page inbox, offers to connect it to whoever can create inboxes', async () => {
      const fb = fbWith('no_inbox');
      const shell = await mountShell([{ key: 'FACEBOOK', adaptador: fb }], {
        canCreateInbox: true,
      });

      const card = shell.find('[data-ad-comments-state="no_inbox"]');
      expect(card.text()).toContain(said('FACEBOOK.NO_INBOX_TITLE'));
      expect(card.text()).toContain(said('FACEBOOK.NO_INBOX'));
      expect(card.text()).not.toContain(said('FACEBOOK.NO_INBOX_ASK'));
      await card.find('[data-ad-comments-action="no_inbox"]').trigger('click');

      expect(fb.entrar).toHaveBeenCalledWith('no_inbox', '120');
    });

    it('without the Page inbox and without inbox permission, says who can connect it', async () => {
      const shell = await mountShell(
        [{ key: 'FACEBOOK', adaptador: fbWith('no_inbox') }],
        { canCreateInbox: false }
      );

      const card = shell.find('[data-ad-comments-state="no_inbox"]');
      expect(card.text()).toContain(said('FACEBOOK.NO_INBOX_ASK'));
      expect(card.find('[data-ad-comments-action]').exists()).toBe(false);
    });

    it('a refusal for the Page inbox says why and reads the tab again', async () => {
      const fb = adaptador(ready([comment('1')]));
      fb.ocultar.mockRejectedValue(refused(403, 'not_inbox_member'));
      const shell = await mountShell([{ key: 'FACEBOOK', adaptador: fb }]);

      await shell
        .findComponent({ name: 'MetaAdsCommentRow' })
        .props('acoes')
        .ocultar(comment('1'), true);
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith(
        said('FACEBOOK.ERRORS.NOT_INBOX_MEMBER')
      );
      expect(fb.listar).toHaveBeenCalledTimes(2);
    });

    it('outside the Page inbox, explains it without any button', async () => {
      const shell = await mountShell(
        [{ key: 'FACEBOOK', adaptador: fbWith('not_inbox_member') }],
        { canCreateInbox: true }
      );

      const card = shell.find('[data-ad-comments-state="not_inbox_member"]');
      expect(card.text()).toContain(said('FACEBOOK.NOT_INBOX_MEMBER_TITLE'));
      expect(card.text()).toContain(said('FACEBOOK.NOT_INBOX_MEMBER'));
      expect(card.find('[data-ad-comments-action]').exists()).toBe(false);
    });
  });

  // #2358: no Instagram, ver e agir pedem ver a caixa; o servidor manda `not_inbox_member` no lugar da lista.
  it('says the comments stay with the Instagram team for someone outside the inbox', async () => {
    const ig = adaptador({ ...ready([]), status: 'not_inbox_member' });
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);

    const card = shell.find('[data-ad-comments-state="not_inbox_member"]');
    expect(card.text()).toContain(said('INSTAGRAM.NOT_INBOX_MEMBER_TITLE'));
    expect(card.text()).toContain('@loja');
    expect(card.find('[data-ad-comments-action]').exists()).toBe(false);
    expect(shell.find('[data-ad-comments-list]').exists()).toBe(false);
  });

  it('reads the tab again when an action is refused for someone outside the inbox', async () => {
    const ig = adaptador(ready([comment('1')]));
    ig.responder.mockRejectedValue(refused(403, 'not_inbox_member'));
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);

    await shell
      .findComponent({ name: 'MetaAdsCommentRow' })
      .props('acoes')
      .responder(comment('1'), 'Oi');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(said('ERRORS.NOT_INBOX_MEMBER'));
    expect(ig.listar).toHaveBeenCalledTimes(2);
  });

  // #2358: o botão de entrar só aparece para quem chega ao fim do caminho; os outros leem a quem pedir.
  it('hides the login button and says whom to ask when the tab says this person cannot log in', async () => {
    const ig = adaptador({ ...ready([]), status: 'needs_login' });
    const podeEntrar = vi.fn().mockReturnValue(false);
    const shell = await mountShell([
      { key: 'INSTAGRAM', adaptador: ig, podeEntrar },
    ]);

    expect(podeEntrar).toHaveBeenCalledWith('needs_login');
    expect(shell.find('[data-ad-comments-action]').exists()).toBe(false);
    expect(shell.find('[data-ad-comments-ask]').text()).toBe(
      said('INSTAGRAM.NEEDS_LOGIN_ASK')
    );
  });

  it('keeps the login button for whoever manages the ads on a tab without podeEntrar (Facebook)', async () => {
    const fb = adaptador({ ...ready([]), status: 'needs_login' });
    const shell = await mountShell([{ key: 'FACEBOOK', adaptador: fb }]);

    expect(shell.find('[data-ad-comments-action="needs_login"]').exists()).toBe(
      true
    );
    expect(shell.find('[data-ad-comments-ask]').exists()).toBe(false);
  });

  it('shows the connect button when the tab says this person can create the inbox', async () => {
    const ig = adaptador({ ...ready([]), status: 'not_connected' });
    const shell = await mountShell([
      { key: 'INSTAGRAM', adaptador: ig, podeEntrar: () => true },
    ]);

    expect(
      shell.find('[data-ad-comments-action="not_connected"]').exists()
    ).toBe(true);
    expect(shell.find('[data-ad-comments-ask]').exists()).toBe(false);
  });

  it('says when Instagram did not confirm the private reply and lets the manager release it', async () => {
    const pending = {
      ...comment('1'),
      can_reply_private: false,
      private_reply: {
        sent_at: new Date().toISOString(),
        confirmed: false,
        can_release: true,
      },
    };
    const ig = adaptador(ready([pending]));
    ig.liberar = vi.fn().mockResolvedValue({ id: '1' });
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);

    expect(shell.find('[data-ad-comment-private-sent]').text()).toContain(
      said('PRIVATE_UNCONFIRMED')
    );
    await shell.find('[data-ad-comment-private-release]').trigger('click');
    await flushPromises();

    expect(ig.liberar).toHaveBeenCalledWith('120', '1');
    expect(useAlert).toHaveBeenCalledWith(said('PRIVATE_RELEASED'));
  });

  it('keeps the next page in the tab that asked for it when the tab changes meanwhile', async () => {
    const many = ['1', '2', '3'].map(id => comment(id));
    const ig = adaptador({ ...ready(many), next_cursor: 'C2' });
    const fb = adaptador(ready([comment('f1')]));
    let release;
    ig.mais.mockReturnValue(
      new Promise(resolve => {
        release = resolve;
      })
    );
    const shell = await mountShell([
      { key: 'INSTAGRAM', adaptador: ig },
      { key: 'FACEBOOK', adaptador: fb },
    ]);

    await shell.find('[data-ad-comments-more]').trigger('click');
    await shell.find('[data-ad-comments-tab="FACEBOOK"]').trigger('click');
    release({ comments: [comment('4')], next_cursor: null });
    await flushPromises();

    expect(
      shell
        .findAll('[data-comment-id]')
        .map(row => row.attributes('data-comment-id'))
    ).toEqual(['f1']);
    await shell.find('[data-ad-comments-tab="INSTAGRAM"]').trigger('click');
    await shell.find('[data-ad-comments-more]').trigger('click');
    expect(shell.find('[data-comment-id="4"]').exists()).toBe(true);
    expect(ig.mais).toHaveBeenCalledTimes(1);
  });

  // #4039
  it('keeps loading while the newest read is on its way, even after an older one lands', async () => {
    const answers = [];
    const ig = adaptador(ready([]));
    ig.listar.mockImplementation(
      () =>
        new Promise(resolve => {
          answers.push(resolve);
        })
    );
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);
    await shell.setProps({ adId: '121' });
    answers[0](ready([comment('1')]));
    await flushPromises();

    expect(shell.find('[data-ad-comments-empty]').exists()).toBe(false);
    expect(shell.findComponent({ name: 'Spinner' }).exists()).toBe(true);

    answers[1](ready([comment('2')]));
    await flushPromises();
    expect(shell.find('[data-comment-id="2"]').exists()).toBe(true);
    expect(shell.find('[data-comment-id="1"]').exists()).toBe(false);
  });

  // #4039
  it('keeps the fresh reply when "Ver mais" lands after the reread, repeating nobody', async () => {
    const ig = adaptador({ ...ready([comment('1')]), next_cursor: 'C2' });
    ig.responder.mockResolvedValue({});
    let release;
    ig.mais.mockReturnValueOnce(
      new Promise(resolve => {
        release = resolve;
      })
    );
    const shell = await mountShell([{ key: 'INSTAGRAM', adaptador: ig }]);
    const respondida = {
      ...comment('1'),
      replies: [
        {
          id: 'r1',
          text: 'Aqui está!',
          author: { is_page: true, name: 'Loja' },
        },
      ],
    };

    await shell.find('[data-ad-comments-more]').trigger('click');
    ig.listar.mockResolvedValue({ ...ready([respondida]), next_cursor: 'C2' });
    await shell.find('[data-ad-comment-actions] button').trigger('click');
    await shell.find('textarea').setValue('Aqui está!');
    await shell.find('form').trigger('submit');
    await flushPromises();
    release({ comments: [comment('1'), comment('2')], next_cursor: null });
    await flushPromises();

    expect(shell.text()).toContain('Aqui está!');
    expect(
      shell
        .findAll('[data-comment-id]')
        .map(row => row.attributes('data-comment-id'))
        .filter(id => id !== 'r1')
    ).toEqual(['1', '2']);
  });

  // #4039: o "Responder no anúncio" de "Esperando você" cai no comentário da pessoa, na aba da rede dela.
  describe('opens at the comment the person came for', () => {
    beforeEach(() => {
      Element.prototype.scrollIntoView = vi.fn();
    });
    const abas = fb => [
      { key: 'INSTAGRAM', adaptador: adaptador(ready([comment('i1')])) },
      { key: 'FACEBOOK', adaptador: fb },
    ];
    const procurado = { id: 'f5', rede: 'facebook', escrever: true };
    const cinco = ['f1', 'f2', 'f3', 'f4', 'f5'].map(id => comment(id));

    it('in the right tab, past the first ones shown, with the reply box open', async () => {
      const shell = await mountShell(abas(adaptador(ready(cinco))), {
        procurado,
      });

      const row = shell.find('[data-destaque]');
      expect(row.attributes('data-comment-id')).toBe('f5');
      expect(row.find('textarea').exists()).toBe(true);
      await shell.find('[data-ia-find-back]').trigger('click');
      expect(shell.emitted('voltar')).toHaveLength(1);
      expect(shell.find('[data-comment-id="f1"]').element.style.display).toBe(
        'none'
      );
      expect(shell.find('[data-ad-comments-tabs]').element.style.display).toBe(
        'none'
      );
      expect(shell.emitted('foco').at(-1)).toEqual([true]);

      await row.find('textarea').setValue('Aqui está!');
      await shell.find('[data-ia-find-all]').trigger('click');
      await flushPromises();
      expect(shell.find('[data-comment-id="f1"]').element.style.display).toBe(
        ''
      );
      expect(shell.find('[data-destaque]').exists()).toBe(false);
      expect(shell.find('textarea').element.value).toBe('Aqui está!');
      expect(shell.emitted('foco').at(-1)).toEqual([false]);
    });

    it('keeps the comment on screen when newer ones push it down', async () => {
      const fb = adaptador(ready(cinco));
      const shell = await mountShell(abas(fb), { procurado });
      const respondido = {
        ...cinco[4],
        replies: [
          { ...comment('r1'), author: { username: 'loja', is_page: true } },
        ],
      };
      fb.listar.mockResolvedValue(
        ready([comment('f0'), ...cinco.slice(0, 4), respondido])
      );
      await shell.find('[data-destaque] textarea').setValue('Aqui está!');
      await shell.find('[data-destaque] form').trigger('submit');
      await flushPromises();

      expect(shell.find('[data-destaque]').attributes('data-comment-id')).toBe(
        'f5'
      );
      expect(shell.find('[data-ad-comment-answered]').exists()).toBe(true);
    });

    it('rereads one more page when newer comments push it to the next one', async () => {
      const fb = adaptador(ready(cinco));
      const shell = await mountShell(abas(fb), { procurado });
      fb.listar.mockResolvedValue({
        ...ready([comment('f0'), ...cinco.slice(0, 4)]),
        next_cursor: 'C2',
      });
      fb.mais.mockResolvedValue({ comments: [cinco[4]], next_cursor: null });
      await shell
        .findComponent({ name: 'MetaAdsCommentRow' })
        .props('acoes')
        .ocultar(cinco[0], true);
      await flushPromises();

      expect(fb.mais).toHaveBeenCalledWith('120', 'C2');
      expect(shell.find('[data-destaque]').attributes('data-comment-id')).toBe(
        'f5'
      );

      // After "see all", the next action keeps the page that reread brought.
      await shell.find('[data-ia-find-all]').trigger('click');
      await flushPromises();
      await shell
        .findComponent({ name: 'MetaAdsCommentRow' })
        .props('acoes')
        .ocultar(cinco[0], true);
      await flushPromises();
      expect(fb.mais).toHaveBeenCalledTimes(2);
    });

    it('does not call it answered while Meta has not confirmed the private message', async () => {
      const semConfirmar = {
        ...cinco[4],
        private_reply: { confirmed: false, can_release: true },
      };
      const shell = await mountShell(abas(adaptador(ready([semConfirmar]))), {
        procurado,
      });

      expect(shell.find('[data-destaque]').exists()).toBe(true);
      expect(shell.find('[data-ad-comment-answered]').exists()).toBe(false);
      expect(
        shell.findComponent({ name: 'AvisoDoComentario' }).props('resolvido')
      ).toBe(false);
    });

    it('calls it answered once there is a public reply, even without that confirmation', async () => {
      const respondido = {
        ...cinco[4],
        private_reply: { confirmed: false, can_release: true },
        replies: [
          { ...comment('r1'), author: { username: 'loja', is_page: true } },
        ],
      };
      const shell = await mountShell(abas(adaptador(ready([respondido]))), {
        procurado,
      });

      expect(shell.find('[data-ad-comment-answered]').exists()).toBe(true);
    });

    it('reads the next pages of that network only', async () => {
      const fb = adaptador({ ...ready(cinco.slice(0, 4)), next_cursor: 'C2' });
      fb.mais.mockResolvedValue({ comments: [cinco[4]], next_cursor: null });
      const lista = abas(fb);
      const shell = await mountShell(lista, { procurado });

      expect(fb.mais).toHaveBeenCalledWith('120', 'C2');
      expect(lista[0].adaptador.mais).not.toHaveBeenCalled();
      expect(shell.find('[data-destaque]').exists()).toBe(true);
    });

    it('says it may have been deleted only after reading everything', async () => {
      const shell = await mountShell(abas(adaptador(ready([cinco[0]]))), {
        procurado,
      });

      expect(shell.find('[data-fase="sumiu"]').text()).toContain('Facebook');
    });

    it('when the first read fails once, reads again without telling', async () => {
      const fb = adaptador(ready(cinco));
      fb.listar.mockRejectedValueOnce(new Error('meta'));
      const shell = await mountShell(abas(fb), { procurado });

      expect(fb.listar).toHaveBeenCalledTimes(2);
      expect(shell.find('[data-destaque]').attributes('data-comment-id')).toBe(
        'f5'
      );
      expect(useAlert).not.toHaveBeenCalled();
    });

    it('when the read fails twice, stays on the notice and looks again', async () => {
      const fb = adaptador(ready(cinco));
      fb.listar
        .mockRejectedValueOnce(new Error('meta'))
        .mockRejectedValueOnce(new Error('meta'));
      const shell = await mountShell(abas(fb), { procurado });

      expect(shell.find('[data-fase="falhou"]').exists()).toBe(true);
      expect(shell.find('[data-ia-find-all]').exists()).toBe(false);
      expect(shell.find('[data-ad-comments-error]').exists()).toBe(false);
      expect(shell.emitted('foco').at(-1)).toEqual([true]);

      let ler;
      fb.listar.mockReturnValueOnce(
        new Promise(resolve => {
          ler = resolve;
        })
      );
      await shell.find('[data-ia-find-more]').trigger('click');
      expect(shell.find('[data-fase="procurando"]').exists()).toBe(true);
      ler(ready(cinco));
      await flushPromises();
      expect(shell.find('[data-destaque]').attributes('data-comment-id')).toBe(
        'f5'
      );
    });

    it('keeps the list as it was when that tab cannot be read', async () => {
      const shell = await mountShell(
        abas(adaptador({ status: 'not_inbox_member', comments: [] })),
        { procurado }
      );

      expect(shell.find('[data-ia-find]').attributes('data-fase')).toBe('');
      expect(shell.emitted('foco').at(-1)).toEqual([false]);
      expect(
        shell.find('[data-ad-comments-state="not_inbox_member"]').exists()
      ).toBe(true);
    });

    it('keeps the comment in sight after the reply, even from the second page', async () => {
      const fb = adaptador({ ...ready(cinco.slice(0, 4)), next_cursor: 'C2' });
      fb.mais.mockResolvedValue({ comments: [cinco[4]], next_cursor: null });
      fb.responder.mockResolvedValue({});
      const shell = await mountShell(abas(fb), { procurado });
      const row = () => shell.find('[data-comment-id="f5"]');

      expect(row().find('[data-ad-comment-actions]').exists()).toBe(false);
      const focus = vi.spyOn(HTMLElement.prototype, 'focus');
      await row().find('textarea').setValue('Aqui está!');
      await row().find('form').trigger('submit');
      await flushPromises();

      expect(fb.responder).toHaveBeenCalledWith('120', 'f5', 'Aqui está!');
      expect(row().attributes('data-destaque')).toBe('true');
      expect(row().find('textarea').exists()).toBe(false);
      expect(row().find('[data-ad-comment-actions]').exists()).toBe(true);
      expect(focus.mock.contexts.at(-1)).toBe(row().element);
      focus.mockRestore();
    });

    it('closes the box as soon as Meta accepts, and keeps the list if the reread fails', async () => {
      const fb = adaptador(ready(cinco));
      const shell = await mountShell(abas(fb), { procurado });
      const row = () => shell.find('[data-comment-id="f5"]');
      let falhar;
      fb.responder.mockResolvedValue({});
      fb.listar.mockReturnValueOnce(
        new Promise((_, reject) => {
          falhar = reject;
        })
      );

      await row().find('textarea').setValue('Aqui está!');
      await row().find('form').trigger('submit');
      await flushPromises();
      expect(row().find('textarea').exists()).toBe(false);

      falhar(new Error('meta'));
      await flushPromises();
      expect(row().exists()).toBe(true);
    });
  });
});
