// #3419 — o painel inteiro, com as rotas reais, aberto onde a cena pede (lista da caixa, aba Conexão ou tela do membro). Só a
// história usa.
import { createMemoryHistory, createRouter } from 'vue-router';
import { createPinia } from 'pinia';
import WootUiKit from 'dashboard/components';
import FluentIcon from 'shared/components/FluentIcon/DashboardIcon.vue';
import painel from 'dashboard/routes/dashboard/dashboard.routes';
import store from 'dashboard/store';
import TelaDoPainel from '../../trazer-conversas/historia/TelaDeTrazer.vue';
import { prepararLoja } from './cenario';

export const instalarPainel = async (app, nome) => {
  const cena = prepararLoja(store, nome);
  const router = createRouter({
    history: createMemoryHistory(),
    routes: painel.routes,
  });
  app.use(createPinia()).use(WootUiKit).use(router);
  app.component('fluent-icon', FluentIcon);
  app.component('TelaDoPainel', TelaDoPainel);
  app.config.globalProperties.$i18n.locale = 'pt_BR';
  await router.push(cena.caminho);
  await router.isReady();
};
