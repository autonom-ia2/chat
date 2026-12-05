// #3326 — o painel inteiro, com as rotas reais, aberto na aba Conexão da caixa. Só a história usa.
import { createMemoryHistory, createRouter } from 'vue-router';
import { createPinia } from 'pinia';
import WootUiKit from 'dashboard/components';
import FluentIcon from 'shared/components/FluentIcon/DashboardIcon.vue';
import painel from 'dashboard/routes/dashboard/dashboard.routes';
import store from 'dashboard/store';
import { prepararLoja } from './cenario';
import TelaDeTrazer from './TelaDeTrazer.vue';

export const instalarPainel = async (app, cena) => {
  prepararLoja(store, cena);
  const router = createRouter({
    history: createMemoryHistory(),
    routes: painel.routes,
  });
  app.use(createPinia()).use(WootUiKit).use(router);
  app.component('fluent-icon', FluentIcon);
  app.component('TelaDeTrazer', TelaDeTrazer);
  app.config.globalProperties.$i18n.locale = 'pt_BR';
  await router.push('/app/accounts/1/settings/inboxes/5/connection');
  await router.isReady();
};
