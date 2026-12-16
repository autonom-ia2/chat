<script setup>
// #3651 — Quem atende: quem da equipe vê e responde as conversas deste canal. Uma lista com caixas de marcar no lugar do
// campo de etiquetas; quem está criando já vem marcada, e "Todas as pessoas" marca a lista inteira. O WhatsApp do celular
// não perguntava isso: o canal nascia sem ninguém, e os atendentes não viam as conversas. Salvar falhou: o aviso fica
// aqui, com as marcações. Quem ainda não leu o QR Code também passa por esta tela, e o "Pronto" diz o passo que falta.
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useEventListener, useOnline } from '@vueuse/core';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import NumeroComBandeira from '../NumeroComBandeira.vue';
import { nomeEEndereco } from '../estadoDoCanal';
import { conexaoDoCanal } from './conexaoDoCanal';
import { useCanalDaJornada } from './useCanalDaJornada';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import PedirAjudaAEquipe from './PedirAjudaAEquipe.vue';
import SemCanal from './SemCanal.vue';
import { ROTAS, rotaDoPasso } from './jornada';
import { esquecerLogin } from './email/emailDaJornada';
import { ondeFoiVisto, vistoNoMesmoSite } from './site/enderecoDoSite';
import { useSinalDoSite } from './site/useSinalDoSite';
import ConectouNoInstagram from './meta/ConectouNoInstagram.vue';
import DesfazendoInstagram from './meta/DesfazendoInstagram.vue';
import {
  canalSaindo,
  liberarCanal,
  ocuparCanal,
  pedidoNoCanal,
} from './meta/canalSaindo';
import { perfilDoInstagram } from './meta/metaDaJornada';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const {
  chave: chaveDoCanal,
  inboxId,
  comIa,
  caixa,
  oficial,
  email,
  site,
  buscando,
  falhou,
  buscarCanais,
  listaDeCanais,
} = useCanalDaJornada();

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.QUEM.${chave}`, valores);

const equipe = useMapGetter('agents/getAgents');
const eu = useMapGetter('getCurrentUser');
const marcados = ref([]);

// 'buscando' | 'pronta' | 'falhou': a lista de pessoas e quem já atende por este canal.
const carga = ref('buscando');
const buscarEquipe = async () => {
  carga.value = 'buscando';
  try {
    const [chegou, { data }] = await Promise.all([
      store.dispatch('agents/get'),
      InboxMembersAPI.show(inboxId.value),
    ]);
    if (!chegou) throw new Error('agents');
    const jaAtendem = (data.payload || []).map(pessoa => pessoa.id);
    marcados.value = [...new Set([eu.value.id, ...jaAtendem])];
    carga.value = 'pronta';
  } catch {
    carga.value = 'falhou';
  }
};
onMounted(() => {
  buscarEquipe();
  // Um canal chegou aqui: o login do e-mail que estivesse marcado terminou, e a marca de "saiu para entrar" não vale
  // mais (senão a próxima conexão abriria em "você voltou sem terminar").
  esquecerLogin();
});

// Quem está criando vem primeiro, como "Você".
const pessoas = computed(() =>
  [...equipe.value]
    .sort((a, b) => (b.id === eu.value.id) - (a.id === eu.value.id))
    .map(pessoa => ({
      id: pessoa.id,
      nome:
        pessoa.id === eu.value.id
          ? tk('VOCE', { nome: pessoa.name })
          : pessoa.name,
      foto: pessoa.thumbnail || pessoa.avatar_url || '',
      nomeDaFoto: pessoa.name,
      papel:
        pessoa.role === 'administrator'
          ? tk('PAPEL.ADMIN')
          : tk('PAPEL.ATENDENTE'),
    }))
);
const soEu = computed(
  () => carga.value === 'pronta' && pessoas.value.length <= 1
);
// #3837: a linha sem caixinha é só para o próprio usuário sozinho na lista; vazia ou com outra pessoa, fica a lista.
const soEuNaLista = computed(
  () => soEu.value && pessoas.value[0]?.id === eu.value.id
);
const todas = computed(
  () =>
    pessoas.value.length > 0 &&
    pessoas.value.every(pessoa => marcados.value.includes(pessoa.id))
);
const algumas = computed(() => marcados.value.length > 0 && !todas.value);

const alternar = id => {
  marcados.value = marcados.value.includes(id)
    ? marcados.value.filter(marcado => marcado !== id)
    : [...marcados.value, id];
};
const alternarTodas = () => {
  marcados.value = todas.value ? [] : pessoas.value.map(pessoa => pessoa.id);
};

// 'conectado', 'falta-qr', 'bloqueado' ou 'parada' (nos dois últimos, ler o QR Code não resolve, e o aviso não promete).
const conexao = computed(() => conexaoDoCanal(caixa.value));
const AVISO_DA_CONEXAO = {
  'falta-qr': { icone: 'i-lucide-qr-code', titulo: 'TITULO', texto: 'TEXTO' },
  bloqueado: {
    icone: 'i-lucide-shield-alert',
    titulo: 'TITULO_BLOQUEADO',
    texto: 'TEXTO_BLOQUEADO',
  },
  parada: { icone: 'i-lucide-unplug', titulo: 'TITULO', texto: 'TEXTO_PARADA' },
};
const avisoDaConexao = computed(() => AVISO_DA_CONEXAO[conexao.value]);
// #3651 PR 2: no oficial não há QR Code. Pelo Facebook ou com os dados da Meta, o número já conectou; na Twilio, os dados
// conferiram, e o Pronto diz o passo que só dá para fazer no painel de lá. O registro do número que a Meta ainda pede
// ('parada') o Pronto também explica.
const DO_OFICIAL = {
  conectado: { tom: 'verde', grupo: 'CONECTOU' },
  twilio: { tom: 'verde', grupo: 'CONFERIU' },
  parada: { tom: 'ambar', grupo: 'FALTA_REGISTRO', icone: 'i-lucide-unplug' },
};
const avisoDoOficial = computed(() => {
  const twilio = caixa.value?.channel_type === 'Channel::TwilioSms';
  return DO_OFICIAL[twilio ? 'twilio' : conexao.value] || DO_OFICIAL.parada;
});
const canal = computed(() => nomeEEndereco(caixa.value));

// #3793 PR 5: no e-mail, os textos falam do e-mail, não do número.
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const te = chave => t(`CONECTAR_EMAIL.QUEM.${chave}`);
// #3911: no Instagram, os textos falam do perfil (o @), e o pedido de ajuda é o do Instagram.
const instagram = computed(() => chaveDoCanal.value === 'instagram');
const ti = (texto, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CONECTAR_META.INSTAGRAM.QUEM.${texto}`, valores);
const perfil = computed(() => perfilDoInstagram(caixa.value));
// O perfil errado que está sendo desfeito: a espera toma o lugar da tela, mesmo depois de o canal sumir da loja.
const saindo = computed(() => canalSaindo(inboxId.value));
const prefixoDaAjuda = computed(() =>
  instagram.value ? 'CONECTAR_META.INSTAGRAM.AJUDA' : ''
);

// #3910: no chat do site, os textos falam do site; o chat no ar (visto ou, pela pessoa, "estou vendo o botão") vira uma
// linha, e o que falta colar vira o aviso, com o passo 1 marcado no trilho.
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ts = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.QUEM.${chave}`, valores);
const siteVisto = computed(() => site.value && vistoNoMesmoSite(caixa.value));
const siteNoAr = computed(
  () => siteVisto.value || (site.value && route.query.site === 'visto')
);
// Quem cuida do site pode colar o código com a pessoa nesta tela: a linha fica verde sozinha. Fora do site, nada consulta.
useSinalDoSite(() => caixa.value?.id, {
  chegou: () => !site.value || siteNoAr.value,
});
const pendentes = computed(() => {
  if (site.value) return siteNoAr.value ? [] : [1];
  if (instagram.value) return [];
  return email.value || conexao.value === 'conectado' ? [] : [1];
});

const titulo = computed(() => {
  if (site.value) return soEu.value ? ts('TITULO_SO_EU') : ts('TITULO');
  if (instagram.value) return soEu.value ? ti('TITULO_SO_EU') : ti('TITULO');
  if (soEu.value) return email.value ? te('TITULO_SO_EU') : tk('TITULO_SO_EU');
  if (comIa.value) return tk('TITULO_IA');
  return email.value ? te('TITULO') : tk('TITULO');
});
const apoio = computed(() => {
  // #3837: sozinha, o título e a linha da pessoa já dizem tudo; o apoio repetia.
  if (soEu.value) return '';
  if (site.value) return ts('APOIO');
  if (instagram.value)
    return ti(comIa.value ? 'APOIO_IA' : 'APOIO', { perfil: perfil.value });
  if (email.value) return comIa.value ? te('APOIO_IA') : te('APOIO');
  return comIa.value ? tk('APOIO_IA') : tk('APOIO');
});

const tentou = ref(false);
// Salvar ou desfazer em andamento, nesta ou em outra cópia desta tela (keep-alive): um espera o outro.
const ocupado = computed(() => !!pedidoNoCanal(inboxId.value));
const naoSalvou = ref(false);
// A equipe que o servidor gravou e cujo Pronto não abriu (a internet caiu, o painel foi atualizado). Com as mesmas pessoas
// marcadas, Continuar só abre o Pronto: gravar de novo desfaria o que outro administrador tivesse mudado nesse meio-tempo.
// Abre carregando a página inteira, porque o painel aberto pode ser o antigo, que nunca acharia a tela.
const gravada = ref(null);
const faltaSoAbrir = computed(
  () =>
    gravada.value?.length === marcados.value.length &&
    marcados.value.every(id => gravada.value.includes(id))
);
const online = useOnline();
const abrindo = computed(() => pedidoNoCanal(inboxId.value) === 'abrindo');
// Abrir o Pronto com a página inteira ocupa o canal: nem outro toque, nem o desfazer do Instagram entram no meio. Solta
// também se a página não sair: a pessoa cancelou a saída (o painel pergunta durante uma ligação) ou parou a carga, e voltar
// pelo navegador pode devolver esta página como estava.
const ESPERA_DA_ABERTURA = 10 * 1000;
let soltarAbertura = () => {};
const abrirPagina = endereco => {
  const id = inboxId.value;
  ocuparCanal(id, 'abrindo');
  const relogio = setTimeout(() => soltarAbertura(), ESPERA_DA_ABERTURA);
  soltarAbertura = () => {
    clearTimeout(relogio);
    if (pedidoNoCanal(id) === 'abrindo') liberarCanal(id);
  };
  window.location.assign(endereco);
};
const oQueFalta = computed(() => {
  if (abrindo.value) return tk('SO_FALTA_ABRIR.ABRINDO');
  return online.value
    ? tk('SO_FALTA_ABRIR.TEXTO')
    : tk('SO_FALTA_ABRIR.SEM_INTERNET');
});
useEventListener(window, 'pageshow', () => soltarAbertura());
onBeforeUnmount(() => soltarAbertura());
const ninguem = computed(() => tentou.value && !marcados.value.length);
const salvar = async () => {
  if (ocupado.value) return;
  tentou.value = true;
  if (!marcados.value.length) return;
  const pronto = rotaDoPasso(route, ROTAS.PRONTO);
  if (faltaSoAbrir.value) {
    // Sem internet, sair daqui daria na página de erro do navegador: o aviso diz o que esperar.
    if (online.value) abrirPagina(router.resolve(pronto).href);
    return;
  }
  const id = inboxId.value;
  ocuparCanal(id, 'salvando');
  naoSalvou.value = false;
  // Sem a resposta deste pedido, ninguém sabe qual lista ficou no servidor.
  gravada.value = null;
  const lista = [...marcados.value];
  try {
    await InboxMembersAPI.update({ inboxId: id, agentList: lista });
  } catch {
    naoSalvou.value = true;
    liberarCanal(id);
    return;
  }
  try {
    // Outra cópia desta tela (keep-alive) pode ter desfeito o canal enquanto esta salvava. A trava só solta com o Pronto
    // aberto: na internet lenta ele demora a carregar, e até lá daria para desfazer o canal.
    if (!saindo.value) await router.replace(pronto);
  } catch {
    gravada.value = lista;
  } finally {
    liberarCanal(id);
  }
};
</script>

<template>
  <DesfazendoInstagram v-if="saindo" :saindo="saindo" />
  <SemCanal
    v-else-if="!caixa"
    :passo="2"
    :titulo="tk('TITULO')"
    :buscando="buscando"
    :falhou="falhou"
    :lista-de-canais="listaDeCanais"
    @tentar="buscarCanais"
  />
  <MolduraDaJornada
    v-else
    :passo="2"
    :titulo="titulo"
    :canal="chaveDoCanal"
    :oficial="oficial"
    :email="email"
    :pendentes="pendentes"
  >
    <template #apoio>
      <p v-if="apoio">{{ apoio }}</p>
      <p v-if="!instagram" data-canal-da-jornada>
        {{
          $t('CANAIS_DE_ATENDIMENTO.CONECTAR.APOIO_CANAL', { nome: canal.nome })
        }}
        <!-- #3837: no celular o endereço desce inteiro para a linha de baixo, sem o "·" sobrando no começo dela. -->
        <template v-if="canal.endereco">
          <span
            aria-hidden="true"
            class="hidden me-1 sm:inline before:content-['·']"
          />
          <span class="block sm:inline">
            <NumeroComBandeira :texto="canal.endereco" />
          </span>
        </template>
      </p>
    </template>

    <form
      data-quem-atende
      novalidate
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
      @submit.prevent="salvar"
    >
      <!-- Sem a lista de pessoas, o aviso da conexão sai: ele fala em escolher a equipe, e aqui não dá. -->
      <!-- #3793 PR 5: o e-mail só chega aqui depois de entrar e conferir: está recebendo. -->
      <p
        v-if="carga !== 'falhou' && siteNoAr"
        data-conexao="no-site"
        role="status"
        class="flex items-start gap-2 m-0 text-base text-n-slate-12"
      >
        <span
          class="i-lucide-circle-check size-5 mt-0.5 shrink-0 text-n-teal-11"
          aria-hidden="true"
        />
        <span class="flex flex-wrap gap-x-1.5">
          <b class="font-semibold">{{ ts('NO_SITE') }}</b>
          <template v-if="siteVisto">
            <span aria-hidden="true" class="hidden sm:inline">{{
              $t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.SEPARADOR')
            }}</span>
            <span class="break-all text-n-slate-11">
              {{ ts('VISTO_EM', { site: ondeFoiVisto(caixa) }) }}
            </span>
          </template>
        </span>
      </p>
      <AvisoDaJornada
        v-else-if="carga !== 'falhou' && site"
        data-conexao="falta-site"
        tom="azul"
        icone="i-lucide-globe"
        :titulo="ts('FALTA_TITULO')"
        :texto="ts('FALTA_TEXTO')"
      />
      <AvisoDaJornada
        v-else-if="carga !== 'falhou' && email"
        data-conexao="conectou"
        tom="verde"
        :titulo="te('CONECTOU.TITULO')"
        :texto="te('CONECTOU.TEXTO')"
      />
      <ConectouNoInstagram
        v-else-if="carga !== 'falhou' && instagram"
        :caixa="caixa"
        :ocupado="ocupado || carga !== 'pronta'"
      />
      <AvisoDaJornada
        v-else-if="carga !== 'falhou' && oficial"
        :data-conexao="avisoDoOficial.grupo"
        :tom="avisoDoOficial.tom"
        :icone="avisoDoOficial.icone || ''"
        :titulo="tk(`OFICIAL.${avisoDoOficial.grupo}.TITULO`)"
        :texto="tk(`OFICIAL.${avisoDoOficial.grupo}.TEXTO`)"
      />
      <AvisoDaJornada
        v-else-if="carga !== 'falhou' && conexao === 'conectado'"
        data-conexao="conectou"
        tom="verde"
        :titulo="tk('CONECTOU.TITULO')"
        :texto="tk('CONECTOU.TEXTO')"
      />
      <AvisoDaJornada
        v-else-if="carga !== 'falhou'"
        :data-conexao="conexao === 'falta-qr' ? 'falta' : conexao"
        :tom="conexao === 'bloqueado' ? 'rubi' : 'azul'"
        :icone="avisoDaConexao.icone"
        :titulo="tk(`NAO_CONECTOU.${avisoDaConexao.titulo}`)"
        :texto="tk(`NAO_CONECTOU.${avisoDaConexao.texto}`)"
      />

      <AvisoDaJornada
        v-if="carga === 'buscando'"
        data-buscando-equipe
        tom="azul"
        girando
        :titulo="tk('BUSCANDO')"
      />
      <AvisoDaJornada
        v-else-if="carga === 'falhou'"
        data-nao-buscou
        alerta
        :titulo="tk('NAO_BUSCOU.TITULO')"
        :texto="tk('NAO_BUSCOU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-buscar-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tk('NAO_BUSCOU.BOTAO')"
            @click="buscarEquipe"
          />
          <BotaoDaJornada
            data-escolher-depois
            secundario
            :para="rotaDoPasso(route, ROTAS.PRONTO)"
            :rotulo="tk('NAO_BUSCOU.DEPOIS')"
          />
          <PedirAjudaAEquipe
            motivo="EQUIPE_NAO_CARREGOU"
            :caixa="caixa"
            :prefixo="prefixoDaAjuda"
          />
        </template>
      </AvisoDaJornada>

      <template v-else>
        <div v-if="!soEu" class="flex flex-col gap-1.5">
          <h2 class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12">
            {{ tk('MARQUE') }}
          </h2>
          <p class="m-0 text-base leading-relaxed text-n-slate-11">
            {{ tk('MARQUE_APOIO') }}
          </p>
        </div>

        <ul class="flex flex-col gap-2 p-0 m-0 list-none" data-pessoas>
          <li v-if="!soEu">
            <label
              data-todas
              class="flex items-center gap-4 px-4 cursor-pointer min-h-14 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak hover:bg-n-alpha-2 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
            >
              <Checkbox
                :model-value="todas"
                :indeterminate="algumas"
                @update:model-value="alternarTodas"
              />
              <span class="text-base font-semibold text-n-slate-12">
                {{ tk('TODAS') }}
              </span>
            </label>
          </li>
          <!-- #3837: sozinha na equipe, a pessoa aparece sem caixinha. Uma caixa marcada que não desmarca parece escolha e
               não é: a pessoa tentava desmarcar. -->
          <li v-if="soEuNaLista">
            <div
              :data-pessoa="pessoas[0].id"
              data-so-eu
              class="flex items-center gap-4 py-2"
            >
              <Avatar
                :name="pessoas[0].nomeDaFoto"
                :src="pessoas[0].foto"
                :size="40"
                rounded-full
              />
              <span class="flex flex-col min-w-0">
                <span class="text-base font-semibold truncate text-n-slate-12">
                  {{ pessoas[0].nome }}
                </span>
                <span class="text-sm text-n-slate-11">
                  {{ tk('SO_VOCE') }}
                </span>
              </span>
            </div>
          </li>
          <template v-else>
            <li v-for="pessoa in pessoas" :key="pessoa.id">
              <label
                :data-pessoa="pessoa.id"
                class="flex items-center gap-4 px-4 py-2 cursor-pointer min-h-16 rounded-2xl ring-1 ring-inset hover:ring-n-slate-7 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
                :class="
                  marcados.includes(pessoa.id)
                    ? 'bg-n-blue-2 ring-n-blue-7'
                    : 'bg-n-solid-1 ring-n-weak'
                "
              >
                <Checkbox
                  class="shrink-0"
                  :model-value="marcados.includes(pessoa.id)"
                  @update:model-value="alternar(pessoa.id)"
                />
                <Avatar
                  :name="pessoa.nomeDaFoto"
                  :src="pessoa.foto"
                  :size="40"
                  rounded-full
                />
                <span class="flex flex-col min-w-0">
                  <span
                    class="text-base font-semibold truncate text-n-slate-12"
                  >
                    {{ pessoa.nome }}
                  </span>
                  <span class="text-sm text-n-slate-11">{{
                    pessoa.papel
                  }}</span>
                </span>
              </label>
            </li>
          </template>
        </ul>

        <p class="m-0 text-base leading-relaxed text-n-slate-11">
          {{ soEu ? tk('SO_EU_DEPOIS') : tk('FALTA_ALGUEM') }}
        </p>

        <AvisoDaJornada
          v-if="naoSalvou"
          data-nao-salvou
          alerta
          :titulo="tk('NAO_SALVOU.TITULO')"
          :texto="tk('NAO_SALVOU.TEXTO')"
        >
          <template #acoes>
            <BotaoDaJornada
              data-salvar-de-novo
              tipo="submit"
              icone="i-lucide-refresh-cw"
              :carregando="ocupado"
              :rotulo="tk('NAO_SALVOU.BOTAO')"
            />
            <PedirAjudaAEquipe
              motivo="QUEM_ATENDE"
              :caixa="caixa"
              :prefixo="prefixoDaAjuda"
            />
          </template>
        </AvisoDaJornada>

        <!-- Com a equipe grande, o botão acompanha a rolagem: ninguém precisa descer a lista inteira para continuar. -->
        <div
          v-if="!naoSalvou || ninguem"
          data-barra-de-continuar
          class="sticky bottom-0 z-10 flex flex-col gap-3 py-4 -mb-5 border-t rounded-b-3xl bg-n-solid-1 border-n-weak sm:-mb-8"
        >
          <p
            v-if="ninguem"
            role="alert"
            data-ninguem
            class="flex items-start gap-2 m-0 text-base font-semibold text-n-ruby-11"
          >
            <span
              class="i-lucide-circle-alert size-5 shrink-0 mt-0.5"
              aria-hidden="true"
            />
            {{ tk('NINGUEM') }}
          </p>
          <p
            v-else-if="faltaSoAbrir"
            role="alert"
            data-falta-so-abrir
            class="flex items-start gap-2 m-0 text-base text-n-slate-12"
          >
            <span
              class="i-lucide-circle-check size-5 shrink-0 mt-0.5 text-n-teal-11"
              aria-hidden="true"
            />
            <span>
              <strong class="font-semibold">{{
                tk('SO_FALTA_ABRIR.TITULO')
              }}</strong>
              {{ oQueFalta }}
            </span>
          </p>
          <div v-if="!naoSalvou" class="flex flex-col sm:flex-row">
            <BotaoDaJornada
              data-continuar
              tipo="submit"
              seta
              :carregando="ocupado"
              :rotulo="tk('CONTINUAR')"
            />
          </div>
        </div>
      </template>
    </form>
  </MolduraDaJornada>
</template>
