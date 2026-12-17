<script setup>
import { getCurrentInstance } from 'vue';
import { useI18n } from 'vue-i18n';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import AgentesHeroi from '../components/AgentesHeroi.vue';
import ComoComecar from '../components/ComoComecar.vue';
import PapelEscolhido from '../components/PapelEscolhido.vue';
import PaginaHeroi from '../components/pagina/PaginaHeroi.vue';
import AcessoDaSeguradoraForm from '../components/pagina/AcessoDaSeguradoraForm.vue';
import ContratadoModeloPage from '../pages/ContratadoModeloPage.vue';
import {
  MODELO_GARANTIA,
  MODELO_JUSTOS,
  MODELO_UNIVERSAL,
} from '../constants/contratados';
import { MODELOS_DE_RAMO } from '../constants/modelosDeRamo';
import { ESTADO } from '../utils/estadoDoAgente';

// #3967 — o Seguro Garantia Akad ("Helena", nome de exemplo) com as telas de verdade: o cartão em "Vendem sozinhos", a
// página do modelo e o passo 2 com os textos da Akad. Só dados inventados.
const { t } = useI18n();
useI18n().locale.value = 'pt_BR';

// Fora do painel (Histoire), uma loja mínima de mentira.
const globais = getCurrentInstance().appContext.config.globalProperties;
if (!globais.$store) {
  globais.$store = {
    getters: {
      getCurrentAccountId: 1,
      getCurrentUser: { id: 1, accounts: [{ id: 1, role: 'administrator' }] },
      getCurrentCustomRoleId: null,
      getCurrentRole: 'administrator',
      'accounts/isRTL': false,
      'accounts/getAccount': () => ({ id: 1, features: {} }),
      'accounts/isFeatureEnabledonAccount': () => false,
      'globalConfig/get': {},
    },
    dispatch: () => Promise.resolve(),
  };
}

const PLANO = {
  dias_gratis: 7,
  preco_mensal_centavos: 19700,
  moeda: 'BRL',
  situacao: 'gratis',
  dias_restantes: 7,
  ultimo_dia_gratis: null,
  aceite: null,
  parada: null,
  liberado_por: null,
  saiu_do_zero: false,
};
const CONTRATADOS = [MODELO_UNIVERSAL, MODELO_JUSTOS, MODELO_GARANTIA];
const PLANOS = Object.fromEntries(CONTRATADOS.map(modelo => [modelo, PLANO]));

ContratadosAPI.lista = async () => ({
  data: {
    modelos: [MODELO_GARANTIA],
    falta_chave_de_ia: false,
    planos: PLANOS,
  },
});

const NOME = 'Helena';
const acessoDe = (estado, motivo) => ({
  seguradora: 'akad',
  login_dica: estado === 'nao_conferido' ? null : 'co•••lo',
  estado,
  motivo,
  conferido_em: '2026-12-16T12:00:00Z',
});
const agente = acesso => ({
  id: 31,
  name: NOME,
  status: 'draft',
  contratado: {
    modelo: MODELO_GARANTIA,
    nome_agente: NOME,
    nome_corretora: 'Corretora Exemplo',
    sobre_corretora: '',
    acesso,
  },
});

const VARIANTES = [
  { id: 'G1', titulo: 'G1 · Os três prontos em Criar agente', tela: 'area' },
  { id: 'G2', titulo: 'G2 · Página do modelo', tela: 'modelo' },
  { id: 'G3', titulo: 'G3 · Passo 2 vazio', acesso: null },
  {
    id: 'G4',
    titulo: 'G4 · Passo 2 recusado',
    acesso: acessoDe('recusado', 'acesso_recusado'),
  },
  {
    id: 'G5',
    titulo: 'G5 · Passo 2 com a Akad fora do ar',
    acesso: acessoDe('nao_conferido', 'indisponivel'),
  },
  { id: 'G6', titulo: 'G6 · Passo 2 conferido', acesso: acessoDe('ok', null) },
];
</script>

<template>
  <Story
    title="Agentes/Seguro Garantia Akad (contratado)"
    :layout="{ type: 'single', iframe: true }"
  >
    <Variant
      v-for="variante in VARIANTES"
      :key="variante.id"
      :title="variante.titulo"
    >
      <div
        :data-variante="variante.id"
        class="w-full min-h-screen bg-n-background"
      >
        <div
          v-if="variante.tela === 'area'"
          class="flex flex-col w-full max-w-5xl gap-8 px-4 py-6 mx-auto md:px-6"
        >
          <AgentesHeroi
            :titulo="t('AGENTS.JORNADA.CRIAR_EM_PASSOS.COMO.TITULO')"
            :texto="t('AGENTS.JORNADA.CRIAR_EM_PASSOS.COMO.TEXTO_RAMOS')"
          >
            <template #topo>
              <PapelEscolhido papel="atender" class="mb-2" />
            </template>
            <ComoComecar
              papel="atender"
              :ramos="MODELOS_DE_RAMO"
              :contratados="CONTRATADOS"
              :planos-contratados="PLANOS"
              pode-usar
            />
          </AgentesHeroi>
        </div>
        <ContratadoModeloPage
          v-else-if="variante.tela === 'modelo'"
          :modelo="MODELO_GARANTIA"
        />
        <div
          v-else
          class="flex flex-col w-full max-w-5xl gap-6 px-4 py-6 mx-auto md:px-6"
        >
          <PaginaHeroi
            :nome="NOME"
            :estado="ESTADO.FALTA_TERMINAR"
            :onde="t('AGENTS.JORNADA.PAGINA.NENHUM_CANAL')"
            href-lista="#"
            :pode-gerenciar="false"
          />
          <AcessoDaSeguradoraForm
            :agente="agente(variante.acesso)"
            :nome="NOME"
            em-configuracao
          />
        </div>
      </div>
    </Variant>
  </Story>
</template>
