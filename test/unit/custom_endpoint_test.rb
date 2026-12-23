require 'test_helper'

class Country < TestResource

  custom_endpoint :autocomplete, on: :collection, request_method: :get
  custom_endpoint :publish, on: :member, request_method: :post
  custom_endpoint :import, on: :collection, request_method: :post
  custom_endpoint :revise, on: :member, request_method: :patch
  custom_endpoint :verify, on: :member, request_method: :put

end

class Region < TestResource
  belongs_to :country
  custom_endpoint :import, on: :collection, request_method: :post
end

class Pet < TestResource
  self.site = "http://example.com/"
  self.route_format = :dasherized_route

  custom_endpoint :related_pets, on: :member, request_method: :get
  custom_endpoint :vip_pets, on: :collection, request_method: :get

end

class MythicBeasts < TestResource
  self.site = "http://example.com/"
  self.route_format = :camelized_route

  custom_endpoint :related_beasts, on: :member, request_method: :get
  custom_endpoint :ancient_beasts, on: :collection, request_method: :get

end

class CustomEndpointTest < Minitest::Test

  def test_collection_get
    stub_request(:get, "http://example.com/countries/autocomplete?starts_with=bel")
      .to_return(headers: {content_type: "application/vnd.api+json"}, body: {
        data: [
          {id: 1, name: 'Belgium'},
          {id: 2, name: 'Belarus'}
        ]
      }.to_json)

    countries = Country.autocomplete(starts_with: "bel")
    assert_equal 2, countries.length
    assert(countries.all?{|country| country.is_a?(Country)})
    assert_equal [1,2], countries.map(&:id)
  end

  def test_member_post
    stub_request(:post, "http://example.com/countries/1/publish")
      .to_return(headers: {content_type: "application/vnd.api+json"}, body: {
        data: [
          {id: 1, name: 'Belgium'}
        ]
      }.to_json)

    country = Country.new({
      id: 1,
      name: 'Belgium'
    })
    assert(country.publish)
  end

  def test_scoped_collection_get
    scope = Country.includes(:regions).select(:name, :regions)
    request = stub_request(:get, 'http://example.com/countries/autocomplete')
      .with(query: {'include' => 'regions', 'fields' => {'countries' => 'name,regions'}, 'starts_with' => 'bel'})
      .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

    assert_respond_to scope, :autocomplete
    scope.autocomplete(starts_with: 'bel')

    assert_requested request
  end

  def test_scoped_collection_post
    body = {data: {type: 'countries', attributes: {name: 'Belgium'}}}
    request = stub_request(:post, 'http://example.com/countries/import')
      .with(query: {'include' => 'regions', 'fields' => {'countries' => 'name'}}, body: body.to_json)
      .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

    Country.includes(:regions).select(:name).import(body)

    assert_requested request
  end

  def test_scoped_nested_collection_post_keeps_path_params_out_of_query_and_body
    body = {data: {type: 'regions', attributes: {name: 'Flanders'}}}
    request = stub_request(:post, 'http://example.com/countries/1/regions/import')
      .with(query: {'fields' => {'regions' => 'name'}}, body: body.to_json)
      .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

    Region.where(country_id: '1').select(:name).import(body)

    assert_requested request
  end

  def test_member_put_uses_request_includes_and_select
    country = Country.new(id: '1').request_includes(:regions).request_select(:name)
    request = stub_request(:put, 'http://example.com/countries/1/verify')
      .with(query: {'include' => 'regions', 'fields' => {'countries' => 'name'}}, body: {foo: 'bar'}.to_json)
      .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

    country.verify(foo: 'bar')

    assert_requested request
    assert_nil country.request_params.to_params
  end

  def test_member_endpoint_respects_keep_request_params
    with_altered_config(Country, keep_request_params: true) do
      country = Country.new(id: '1').request_includes(:regions).request_select(:name)
      stub_request(:post, 'http://example.com/countries/1/publish')
        .with(query: {'include' => 'regions', 'fields' => {'countries' => 'name'}})
        .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

      country.publish

      assert_equal({include: 'regions', fields: {countries: 'name'}}, country.request_params.to_params)
    end
  end

  def test_failed_member_endpoint_keeps_request_params
    country = Country.new(id: '1').request_includes(:regions)
    stub_request(:put, 'http://example.com/countries/1/verify')
      .with(query: {'include' => 'regions'})
      .to_return(status: 422, headers: {content_type: 'application/vnd.api+json'},
                 body: {errors: [{detail: 'Could not verify'}]}.to_json)

    result = country.verify(foo: 'bar')

    assert result.has_errors?
    assert_equal({include: 'regions'}, country.request_params.to_params)
  end

  def test_collection_post_with_separate_query_params
    body = {data: {type: 'countries', attributes: {name: 'Belgium'}}}
    query = Country.includes(:regions).select(:name, regions: [:code]).params
    request = stub_request(:post, 'http://example.com/countries/import')
      .with(query: {'include' => 'regions', 'fields' => {'countries' => 'name', 'regions' => 'code'}},
            body: body.to_json)
      .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

    Country.import(body, query)

    assert_requested request
  end

  def test_member_patch_with_separate_query_params
    body = {data: {id: '1', type: 'countries', attributes: {name: 'Belgium'}}}.freeze
    query = {include: 'regions', fields: {countries: 'name'}}
    request = stub_request(:patch, 'http://example.com/countries/1/revise')
      .with(query: {'include' => 'regions', 'fields' => {'countries' => 'name'}}, body: body.to_json)
      .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

    Country.new(id: '1').revise(body, query)

    assert_requested request
  end

  def test_member_put_still_sends_a_single_hash_as_the_body
    request = stub_request(:put, 'http://example.com/countries/1/verify')
      .with(body: {foo: 'bar', include: 'regions'}.to_json)
      .to_return(headers: {content_type: 'application/vnd.api+json'}, body: {data: []}.to_json)

    Country.new(id: '1').verify(foo: 'bar', include: 'regions')

    assert_requested request
  end

  def test_collection_methods_should_not_add_methods_to_all_classes
    assert !Class.respond_to?(:autocomplete), "adding a custom method should not add methods to all classes"
  end

  def test_member_dasherized_route_format_converts_custom_endpoint
    stub_request(:get, "http://example.com/pets/1/related-pets")
      .to_return(headers: {content_type: "application/vnd.api+json"}, body: {
        data: [
          {id: 1, type: 'pets'},
          {id: 2, type: 'pets'},
        ]
      }.to_json)

    pet = Pet.new({id: 1, name: 'Otto'})
    pet.mark_as_persisted!

    related_pets = pet.related_pets

    assert_equal 2, related_pets.length
    assert_equal [1,2], related_pets.map(&:id)
  end

  def test_collection_dasherized_route_format_converts_custom_endpoint
    stub_request(:get, "http://example.com/pets/vip-pets")
      .to_return(headers: {content_type: "application/vnd.api+json"}, body: {
        data: [
          {id: 4, type: 'pets'},
          {id: 5, type: 'pets'},
          {id: 6, type: 'pets'}
        ]
      }.to_json)

      vip_pets = Pet.vip_pets

      assert_equal 3, vip_pets.length
      assert_equal [4,5,6], vip_pets.map(&:id)
  end

  def test_member_camelized_route_format_converts_custom_endpoint
    stub_request(:get, "http://example.com/mythicBeasts/1/relatedBeasts")
      .to_return(headers: {content_type: "application/vnd.api+json"}, body: {
        data: [
          {id: 1, type: 'mythic-beasts'},
          {id: 2, type: 'mythic-beasts'},
        ]
      }.to_json)

    dragon = MythicBeasts.new({id: 1, name: 'Dragon'})
    dragon.mark_as_persisted!

    related_beasts = dragon.related_beasts

    assert_equal 2, related_beasts.length
    assert_equal [1,2], related_beasts.map(&:id)
  end

  def test_collection_camelized_route_format_converts_custom_endpoint
    stub_request(:get, "http://example.com/mythicBeasts/ancientBeasts")
      .to_return(headers: {content_type: "application/vnd.api+json"}, body: {
        data: [
          {id: 4, type: 'mythic-beasts'},
          {id: 5, type: 'mythic-beasts'},
          {id: 6, type: 'mythic-beasts'}
        ]
      }.to_json)

      ancient_beasts = MythicBeasts.ancient_beasts

      assert_equal 3, ancient_beasts.length
      assert_equal [4,5,6], ancient_beasts.map(&:id)
  end

end
